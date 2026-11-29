#include <QGuiApplication>
#include <QIcon>
#include <QPixmap>

#include <cstddef>

extern "C" void quiver_set_window_icon(const unsigned char *data, std::size_t len) {
    QPixmap image;
    if (image.loadFromData(data, static_cast<unsigned int>(len))) {
        QGuiApplication::setWindowIcon(QIcon(image));
    }
}
