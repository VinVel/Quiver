mod gui;

use clap::Parser;

#[derive(Parser)]
#[command(version, about = "Desktop interface for yt-dlp")]
struct Cli {}

fn main() {
    let _ = Cli::parse();
    gui::run();
}
