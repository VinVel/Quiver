use std::sync::Arc;

use base64::{Engine as _, engine::general_purpose::STANDARD};
use directories::BaseDirs;
use qtbridge::{QApp, QmlObject, qobject};
use quiver_lib::{
    download::{DownloadEvent, DownloadRequest, DownloadService},
    presets::{self, DownloadPresetInput, PresetCommandPreview},
    settings::{DownloadInputSettings, SettingsStore},
};
use scraper::{Html, Selector};
use tokio::sync::mpsc;

const ICONS: &[(&str, &str)] = &[
    ("download", include_str!("../lucide/icons/download.svg")),
    (
        "file-video",
        include_str!("../lucide/icons/file-video-camera.svg"),
    ),
    ("file-audio", include_str!("../lucide/icons/file-music.svg")),
    (
        "directory",
        include_str!("../lucide/icons/hard-drive-download.svg"),
    ),
    ("cookie", include_str!("../lucide/icons/cookie.svg")),
    ("license", include_str!("../lucide/icons/file-text.svg")),
    ("cancel", include_str!("../lucide/icons/x.svg")),
    ("info", include_str!("../lucide/icons/info.svg")),
];

struct LicenseRow {
    html: String,
    monospace: bool,
}

pub struct Backend {
    url: String,
    directory: String,
    cookies: String,
    preview: String,
    running: bool,
    selected: i32,
    advanced: bool,
    settings: SettingsStore,
    service: Arc<DownloadService>,
    runtime: tokio::runtime::Runtime,
    log: AnsiLog,
    licenses: Vec<LicenseRow>,
}

impl Default for Backend {
    fn default() -> Self {
        let config = BaseDirs::new().map_or_else(
            || std::env::temp_dir().join("net.velcore.quiver"),
            |base| base.config_dir().join("net.velcore.quiver"),
        );
        let settings = SettingsStore::new(config);
        let inputs = settings.download_inputs();
        Self {
            url: String::new(),
            directory: inputs.directory,
            cookies: inputs.cookies_path,
            preview: String::new(),
            running: false,
            selected: 0,
            advanced: false,
            settings,
            service: Arc::new(DownloadService::default()),
            runtime: tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .enable_all()
                .build()
                .expect("Tokio runtime"),
            log: AnsiLog::default(),
            licenses: license_rows(),
        }
    }
}

#[qobject(Singleton)]
impl Backend {
    qproperty!("url", Member = url, Notify = url_changed);
    qproperty!("directory", Member = directory, Notify = directory_changed);
    qproperty!("cookies", Member = cookies, Notify = cookies_changed);
    qproperty!("preview", Member = preview, Notify = preview_changed);
    qproperty!("running", Member = running, Notify = running_changed);
    qproperty!("selected", Member = selected, Notify = selected_changed);
    qproperty!("advanced", Member = advanced, Notify = advanced_changed);

    #[qsignal]
    fn url_changed(&mut self);
    #[qsignal]
    fn directory_changed(&mut self);
    #[qsignal]
    fn cookies_changed(&mut self);
    #[qsignal]
    fn preview_changed(&mut self);
    #[qsignal]
    fn running_changed(&mut self);
    #[qsignal]
    fn selected_changed(&mut self);
    #[qsignal]
    fn advanced_changed(&mut self);
    #[qsignal(qml_name = "outputRow")]
    fn output_row(&mut self, html: String, replace: bool);
    #[qsignal(qml_name = "clearOutput")]
    fn clear_output(&mut self);
    #[qsignal(qml_name = "pickerFallback")]
    fn picker_fallback(&mut self, directory: bool);

    #[qslot(qml_name = "setUrl")]
    fn set_url(&mut self, value: String) {
        if self.url != value {
            self.url = value;
            self.url_changed();
            self.refresh_preview();
        }
    }

    #[qslot(qml_name = "setDirectory")]
    fn set_directory(&mut self, value: String) {
        if self.directory != value {
            self.directory = value;
            self.directory_changed();
            self.save_inputs();
            self.refresh_preview();
        }
    }

    #[qslot(qml_name = "setCookies")]
    fn set_cookies(&mut self, value: String) {
        if self.cookies != value {
            self.cookies = value;
            self.cookies_changed();
            self.save_inputs();
            self.refresh_preview();
        }
    }

    #[qslot(qml_name = "useDirectoryUrl")]
    #[allow(clippy::ptr_arg, reason = "Qt Bridge QML slot uses a String reference")]
    fn use_directory_url(&mut self, value: &String) {
        if let Some(path) = local_path(value) {
            self.set_directory(path);
        }
    }

    #[qslot(qml_name = "useCookiesUrl")]
    #[allow(clippy::ptr_arg, reason = "Qt Bridge QML slot uses a String reference")]
    fn use_cookies_url(&mut self, value: &String) {
        if let Some(path) = local_path(value) {
            self.set_cookies(path);
        }
    }

    #[qslot(qml_name = "selectPreset")]
    fn select_preset(&mut self, index: i32) {
        if !(0..8).contains(&index) || index == self.selected {
            return;
        }
        self.selected = index;
        self.selected_changed();
        if !presets::is_youtube_video_preset(self.preset().id) && self.advanced {
            self.advanced = false;
            self.advanced_changed();
        }
        self.refresh_preview();
    }

    #[qslot(qml_name = "setAdvanced")]
    fn set_advanced(&mut self, value: bool) {
        let value = value && presets::is_youtube_video_preset(self.preset().id);
        if self.advanced != value {
            self.advanced = value;
            self.advanced_changed();
        }
    }

    #[qslot(qml_name = "startDownload")]
    fn start_download(&mut self) {
        if self.running {
            return;
        }
        let Some(preview) = self.current_preview() else {
            self.show_output_message("Enter a URL before downloading.");
            return;
        };
        self.log = AnsiLog::default();
        self.clear_output();
        self.running = true;
        self.running_changed();
        let request = DownloadRequest {
            preset_id: preview.preset.id,
            link: self.url.clone(),
            args: preview.args,
            advanced_subtitle_pipeline: self.advanced,
        };
        let service = Arc::clone(&self.service);
        let handle = self.get_thread_handle();
        self.runtime.spawn(async move {
            let (sender, mut receiver) = mpsc::unbounded_channel();
            let task = tokio::spawn(async move {
                let _ = service.run(request, sender).await;
            });
            while let Some(event) = receiver.recv().await {
                handle.invoke_mut(move |backend| backend.on_download_event(event));
            }
            let _ = task.await;
        });
    }

    #[qslot(qml_name = "cancelDownload")]
    fn cancel_download(&mut self) {
        if self.running {
            self.service.cancel();
            self.show_output_message("Cancelling download…");
        }
    }

    #[qslot(qml_name = "chooseDirectory")]
    fn choose_directory(&self) {
        self.choose_path(true);
    }

    #[qslot(qml_name = "chooseCookies")]
    fn choose_cookies(&self) {
        self.choose_path(false);
    }

    #[qslot(qml_name = "iconUrl")]
    #[allow(
        clippy::unused_self,
        clippy::ptr_arg,
        reason = "Qt Bridge exposes String references as instance slots"
    )]
    fn icon_url(&self, name: &String, color: &String) -> String {
        ICONS
            .iter()
            .find(|(key, _)| *key == name)
            .map_or_else(String::new, |(_, svg)| {
                let color = if color.starts_with('#') && color.len() == 9 {
                    format!("#{}", &color[3..])
                } else {
                    color.clone()
                };
                let svg = svg.replace("currentColor", &color);
                format!("data:image/svg+xml;base64,{}", STANDARD.encode(svg))
            })
    }

    #[qslot(qml_name = "licenseCount")]
    fn license_count(&self) -> i32 {
        i32::try_from(self.licenses.len()).unwrap_or(i32::MAX)
    }

    #[qslot(qml_name = "licenseHtml")]
    fn license_html(&self, index: i32) -> String {
        usize::try_from(index)
            .ok()
            .and_then(|index| self.licenses.get(index))
            .map_or_else(String::new, |row| row.html.clone())
    }

    #[qslot(qml_name = "licenseMonospace")]
    fn license_monospace(&self, index: i32) -> bool {
        usize::try_from(index)
            .ok()
            .and_then(|index| self.licenses.get(index))
            .is_some_and(|row| row.monospace)
    }

    fn preset(&self) -> presets::DownloadPreset {
        presets::all_presets()[usize::try_from(self.selected).unwrap_or(0)].clone()
    }

    fn current_preview(&self) -> Option<PresetCommandPreview> {
        presets::command_preview(
            self.preset().id,
            &DownloadPresetInput {
                link: self.url.clone(),
                directory: Some(self.directory.clone()),
                cookies_path: Some(self.cookies.clone()),
            },
        )
        .ok()
    }

    fn refresh_preview(&mut self) {
        let new_preview = self.current_preview().map_or_else(String::new, |preview| {
            let mut command = String::from("yt-dlp");
            for arg in preview.args {
                command.push(' ');
                command.push_str(&quote_argument(&arg));
            }
            command
        });
        if self.preview != new_preview {
            self.preview = new_preview;
            self.preview_changed();
        }
    }

    fn save_inputs(&mut self) {
        if let Err(error) = self.settings.set_download_inputs(DownloadInputSettings {
            directory: self.directory.clone(),
            cookies_path: self.cookies.clone(),
        }) {
            self.show_output_message(&error.to_string());
        }
    }

    fn show_output_message(&mut self, message: &str) {
        let prefix = if self.log.live_row { "\n" } else { "" };
        for (html, replace) in self.log.push(&format!("{prefix}\x1b[0m{message}\n")) {
            self.output_row(html, replace);
        }
    }

    fn on_download_event(&mut self, event: DownloadEvent) {
        match event {
            DownloadEvent::Output { chunk, .. } => {
                for (html, replace) in self.log.push(&chunk) {
                    self.output_row(html, replace);
                }
            }
            DownloadEvent::Finished { success, exit_code } => {
                self.running = false;
                self.running_changed();
                let message = if success {
                    "Download complete.".to_string()
                } else {
                    format!(
                        "Download failed (exit code {}).",
                        exit_code.map_or_else(|| "unknown".into(), |code| code.to_string())
                    )
                };
                self.show_output_message(&message);
            }
            DownloadEvent::Failed(error) => {
                self.running = false;
                self.running_changed();
                self.show_output_message(&error);
            }
        }
    }

    fn choose_path(&self, directory: bool) {
        #[cfg(target_os = "linux")]
        {
            let handle = self.get_thread_handle();
            self.runtime.spawn(async move {
                use ashpd::desktop::file_chooser::SelectedFiles;
                let request = SelectedFiles::open_file()
                    .title(if directory {
                        "Choose save directory"
                    } else {
                        "Choose cookies file"
                    })
                    .directory(directory)
                    .modal(true);
                let result = async {
                    let response = request.send().await?.response()?;
                    let uri = response.uris().first().ok_or(ashpd::Error::NoResponse)?;
                    url::Url::parse(uri.as_str())
                        .ok()
                        .and_then(|url| url.to_file_path().ok())
                        .ok_or(ashpd::Error::NoResponse)
                }
                .await;
                match result {
                    Ok(path) => {
                        let path = path.to_string_lossy().into_owned();
                        handle.invoke_mut(move |backend| {
                            if directory {
                                backend.set_directory(path);
                            } else {
                                backend.set_cookies(path);
                            }
                        });
                    }
                    Err(ashpd::Error::Response(ashpd::desktop::ResponseError::Cancelled)) => {}
                    Err(_) => handle.invoke_mut(move |backend| backend.picker_fallback(directory)),
                }
            });
        }
        #[cfg(not(target_os = "linux"))]
        {
            let handle = self.get_thread_handle();
            handle.invoke_mut(move |backend| backend.picker_fallback(directory));
        }
    }
}

pub fn run() {
    let mut app = QApp::new();
    let icon = include_bytes!("assets/app-icon.png");
    // SAFETY: QApp has created QGuiApplication, and these bytes remain valid for the call.
    unsafe { quiver_set_window_icon(icon.as_ptr(), icon.len()) };
    app.register::<Backend>()
        .load_qml(include_bytes!("qml/Main.qml"))
        .run();
}

unsafe extern "C" {
    fn quiver_set_window_icon(data: *const u8, len: usize);
}

fn quote_argument(arg: &str) -> String {
    if arg
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || "-._/:=?&".contains(c))
    {
        arg.into()
    } else {
        format!("\"{}\"", arg.replace('"', "\\\""))
    }
}

fn local_path(value: &str) -> Option<String> {
    url::Url::parse(value)
        .ok()?
        .to_file_path()
        .ok()
        .map(|path| path.to_string_lossy().into_owned())
}

fn escape_html(value: &str) -> String {
    value
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

fn license_rows() -> Vec<LicenseRow> {
    let document = Html::parse_document(include_str!("../licenses/third-party.html"));
    let licenses = Selector::parse("li.license").expect("license selector");
    let title = Selector::parse("h3").expect("title selector");
    let links = Selector::parse(".license-used-by a").expect("links selector");
    let text = Selector::parse(".license-text").expect("text selector");
    let mut rows = Vec::new();
    for license in document.select(&licenses) {
        if let Some(heading) = license.select(&title).next() {
            rows.push(LicenseRow {
                html: format!(
                    "<b>{}</b>",
                    escape_html(&heading.text().collect::<String>())
                ),
                monospace: false,
            });
        }
        for link in license.select(&links) {
            let href = link.value().attr("href").unwrap_or("").trim();
            let label = escape_html(&link.text().collect::<String>());
            rows.push(LicenseRow {
                html: format!("<a href=\"{}\">{label}</a>", escape_html(href)),
                monospace: false,
            });
        }
        if let Some(body) = license.select(&text).next() {
            for line in body.text().flat_map(str::lines) {
                rows.push(LicenseRow {
                    html: escape_html(line),
                    monospace: true,
                });
            }
        }
        rows.push(LicenseRow {
            html: String::new(),
            monospace: false,
        });
    }
    rows
}

#[derive(Default)]
struct AnsiLog {
    line: Vec<(Option<String>, String)>,
    line_chars: usize,
    color: Option<String>,
    escape: EscapeState,
    live_row: bool,
}

#[derive(Default)]
enum EscapeState {
    #[default]
    Normal,
    Esc,
    Csi(String),
}

impl AnsiLog {
    fn push(&mut self, chunk: &str) -> Vec<(String, bool)> {
        let mut updates = Vec::new();
        for ch in chunk.chars() {
            match &mut self.escape {
                EscapeState::Esc => {
                    self.escape = if ch == '[' {
                        EscapeState::Csi(String::new())
                    } else {
                        EscapeState::Normal
                    };
                }
                EscapeState::Csi(code) => {
                    if ch == 'm' {
                        let value = std::mem::take(code);
                        self.escape = EscapeState::Normal;
                        self.apply_sgr(&value);
                    } else if ch.is_ascii_digit() || ch == ';' {
                        if code.len() < 40 {
                            code.push(ch);
                        } else {
                            self.escape = EscapeState::Normal;
                        }
                    } else {
                        self.escape = EscapeState::Normal;
                    }
                }
                EscapeState::Normal => match ch {
                    '\x1b' => self.escape = EscapeState::Esc,
                    '\r' => {
                        self.line.clear();
                        self.line_chars = 0;
                    }
                    '\n' => {
                        updates.push((self.html(), self.live_row));
                        self.line.clear();
                        self.line_chars = 0;
                        self.live_row = false;
                    }
                    _ if !ch.is_control() => {
                        if self
                            .line
                            .last()
                            .is_some_and(|(color, _)| color == &self.color)
                        {
                            self.line.last_mut().expect("last run").1.push(ch);
                        } else {
                            self.line.push((self.color.clone(), ch.to_string()));
                        }
                        self.line_chars += 1;
                        if self.line_chars > 20_000 {
                            self.line.clear();
                            self.line.push((None, "… earlier text omitted …".into()));
                            self.line_chars = 24;
                        }
                    }
                    _ => {}
                },
            }
        }
        if !self.line.is_empty() {
            updates.push((self.html(), self.live_row));
            self.live_row = true;
        }
        updates
    }

    fn html(&self) -> String {
        let mut fragments = Vec::new();
        let mut remaining = 90_000_usize;
        let mut truncated = false;
        for (color, text) in self.line.iter().rev() {
            let overhead = color.as_ref().map_or(0, |color| {
                format!("<span style=\"color:{color}\"></span>").len()
            });
            let escaped = escape_html(text);
            let selected = if escaped.len() + overhead > remaining {
                truncated = true;
                let allowed = remaining.saturating_sub(overhead + 1);
                let mut start = escaped.len().saturating_sub(allowed);
                while !escaped.is_char_boundary(start) {
                    start += 1;
                }
                escaped[start..].to_string()
            } else {
                escaped
            };
            if selected.is_empty() {
                break;
            }
            let fragment = match color {
                Some(color) => format!("<span style=\"color:{color}\">{selected}</span>"),
                None => selected,
            };
            remaining = remaining.saturating_sub(fragment.len());
            fragments.push(fragment);
            if truncated || remaining == 0 {
                break;
            }
        }
        fragments.reverse();
        let mut html = fragments.concat();
        if truncated {
            html.insert_str(0, "… ");
        }
        html
    }

    fn apply_sgr(&mut self, code: &str) {
        let values: Vec<u8> = code
            .split(';')
            .filter_map(|piece| piece.parse().ok())
            .collect();
        if values.is_empty() || values.contains(&0) || values.contains(&39) {
            self.color = None;
        }
        let basic = [
            "#222222", "#cc3333", "#2a8f55", "#b58900", "#3465a4", "#a347ba", "#1f9aa5", "#dedede",
            "#666666", "#ef5555", "#3dbb70", "#e6bb22", "#6199e6", "#d879ed", "#44c0cf", "#ffffff",
        ];
        for (index, value) in values.iter().enumerate() {
            match *value {
                30..=37 => self.color = Some(basic[usize::from(*value - 30)].into()),
                90..=97 => self.color = Some(basic[usize::from(*value - 90 + 8)].into()),
                38 if values.get(index + 1) == Some(&2) && index + 4 < values.len() => {
                    self.color = Some(format!(
                        "#{:02x}{:02x}{:02x}",
                        values[index + 2],
                        values[index + 3],
                        values[index + 4]
                    ));
                }
                _ => {}
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{AnsiLog, license_rows};

    #[test]
    fn ansi_chunk_boundaries_and_carriage_returns() {
        let mut log = AnsiLog::default();
        assert_eq!(log.push("\x1b[3"), vec![]);
        assert_eq!(
            log.push("1mred"),
            vec![("<span style=\"color:#cc3333\">red</span>".into(), false)]
        );
        assert_eq!(
            log.push("\rgreen"),
            vec![("<span style=\"color:#cc3333\">green</span>".into(), true)]
        );
    }

    #[test]
    fn licenses_are_split_into_rows() {
        let rows = license_rows();
        assert!(rows.len() > 100);
        assert!(rows.iter().any(|row| row.html.contains("href=")));
    }

    #[test]
    fn long_colored_line_stays_bounded() {
        let mut log = AnsiLog::default();
        let updates = log.push(&format!("\x1b[31m{}", "&é".repeat(100_000)));
        assert_eq!(updates.len(), 1);
        assert!(updates[0].0.len() < 100_000);
    }
}
