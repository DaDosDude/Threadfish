%{!?_userunitdir: %global _userunitdir /usr/lib/systemd/user}
Name:       harbour-threadfish
Summary:    Lemmy and PieFed client
Version:    0.8.11
Release:    1
License:    GPLv3
URL:        https://github.com/DaDosDude/Threadfish
Source0:    %{name}-%{version}.tar.bz2
Requires:   sailfishsilica-qt5 >= 0.10.9
Requires:   libsailfishsecrets
Requires:   qt5-qtdeclarative-import-multimedia
Requires:   sailfish-components-webview-qt5
# WebView.qml imports these; they are separate packages (missing on the emulator)
Requires:   sailfish-components-webview-qt5-popups
Requires:   sailfish-components-webview-qt5-pickers
BuildRequires:  pkgconfig(sailfishapp) >= 1.0.2
BuildRequires:  pkgconfig(Qt5Core)
BuildRequires:  pkgconfig(Qt5Qml)
BuildRequires:  pkgconfig(Qt5Quick)
BuildRequires:  pkgconfig(Qt5Network)
BuildRequires:  pkgconfig(Qt5DBus)
BuildRequires:  pkgconfig(sailfishsecrets)
BuildRequires:  pkgconfig(libwebpdemux)
BuildRequires:  pkgconfig(libtiff-4)
BuildRequires:  desktop-file-utils

%description
Native Sailfish OS client for the threadiverse: Lemmy (API v3 and v4)
and PieFed, with multiple accounts.

%prep
%setup -q -n %{name}-%{version}

%build
%qmake5
%make_build

%install
%qmake5_install

desktop-file-install --delete-original \
  --dir %{buildroot}%{_datadir}/applications \
   %{buildroot}%{_datadir}/applications/*.desktop

# The timer only starts something when the user switched the check on (see the .service file).
mkdir -p %{buildroot}%{_userunitdir}/timers.target.wants
ln -s ../harbour-threadfish-check.timer %{buildroot}%{_userunitdir}/timers.target.wants/harbour-threadfish-check.timer

%post
systemctl-user daemon-reload >/dev/null 2>&1 || :
systemctl-user restart harbour-threadfish-check.timer >/dev/null 2>&1 || :

%preun
if [ $1 -eq 0 ]; then
    systemctl-user stop harbour-threadfish-check.timer >/dev/null 2>&1 || :
fi

%postun
systemctl-user daemon-reload >/dev/null 2>&1 || :

%files
%defattr(-,root,root,-)
%{_bindir}/%{name}
%{_datadir}/%{name}
%{_datadir}/applications/%{name}.desktop
%{_datadir}/icons/hicolor/*/apps/%{name}.png
%{_userunitdir}/harbour-threadfish-check.*
%{_userunitdir}/timers.target.wants/harbour-threadfish-check.timer
