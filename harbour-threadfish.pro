TARGET = harbour-threadfish
VERSION = 0.8.12

CONFIG += sailfishapp c++11
QT += network qml dbus
DEFINES += APP_VERSION=\\\"$$VERSION\\\"
QMAKE_CFLAGS += -std=c99

INCLUDEPATH += src 3rdparty/md4c

# Logins of 0.8.8 and older are moved out of Sailfish Secrets when the library is available
# (always on the device); otherwise into QSettings.
packagesExist(sailfishsecrets) {
    # link_pkgconfig runs before sailfishapp.prf adds its own PKGCONFIG,
    # so list sailfishapp here too or -lsailfishapp is dropped.
    PKGCONFIG += sailfishapp sailfishsecrets
    CONFIG += link_pkgconfig
    DEFINES += HAVE_SAILFISH_SECRETS
}

# WebP and TIFF decoders (src/webpplugin.cpp, src/tiffplugin.cpp) use the system libraries;
# sailfishapp is listed again for the same link-order reason as above.
PKGCONFIG += sailfishapp libwebpdemux libwebp libtiff-4
CONFIG += link_pkgconfig

HEADERS += \
    src/apiclient.h \
    src/phone.h \
    src/backend.h \
    src/jsonutil.h \
    src/markdown.h \
    src/emoji.h \
    src/tokenstore.h \
    src/imagecache.h \
    src/logbuffer.h

SOURCES += \
    src/main.cpp \
    src/logbuffer.cpp \
    src/tokenstore.cpp \
    src/imagecache.cpp \
    src/webpplugin.cpp \
    src/tiffplugin.cpp \
    src/apiclient.cpp \
    src/apiclient_notify.cpp \
    src/phone.cpp \
    src/backend.cpp \
    src/backend_v3.cpp \
    src/backend_lemmyv4.cpp \
    src/markdown.cpp \
    src/emoji.cpp \
    3rdparty/md4c/md4c.c \
    3rdparty/md4c/md4c-html.c \
    3rdparty/md4c/entity.c

DISTFILES += \
    src/webpplugin.json src/tiffplugin.json \
    qml/harbour-threadfish.qml \
    qml/cover/CoverPage.qml \
    qml/pages/*.qml \
    qml/components/*.qml \
    qml/components/Utils.js \
    README.md LICENSE \
    rpm/harbour-threadfish.spec \
    harbour-threadfish.desktop

# colour emoji pictures (Noto Emoji, see emoji/LICENSE)
emoji.files = emoji
emoji.path = /usr/share/$${TARGET}
INSTALLS += emoji

# opt-in check for notifications while the app is closed
systemd.files = systemd/harbour-threadfish-check.timer systemd/harbour-threadfish-check.service
systemd.path = /usr/lib/systemd/user
INSTALLS += systemd

SAILFISHAPP_ICONS = 86x86 108x108 128x128 172x172
