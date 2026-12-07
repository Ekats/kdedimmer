Name:           kdedimmer
Version:        1.2.0
Release:        1%{?dist}
Summary:        Click-through screen dimmer overlay for KDE Plasma Wayland

License:        GPL-3.0-or-later
URL:            https://github.com/Ekats/kdedimmer
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtbase-private-devel
BuildRequires:  qt6-qtwayland-devel
BuildRequires:  layer-shell-qt-devel
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  systemd-rpm-macros
Requires:       plasma-workspace

%description
A click-through screen dimmer overlay for KDE Plasma on Wayland,
controllable from the command line and a system tray icon, with a
systemd user service for autostart.

%prep
%autosetup

%build
%cmake
%cmake_build

%install
%cmake_install

%files
%{_bindir}/kdedimmer
%{_userunitdir}/kdedimmer.service
%{_datadir}/plasma/plasmoids/org.kde.kdedimmer/

%changelog
* Tue Dec 08 2026 Ekats <ekkekaha@gmail.com> - 1.2.0-1
- Native Plasma tray applet replaces the StatusNotifierItem icon
- Recreate overlays after sleep and on monitor hotplug
- Keep dimming during Show Desktop and Alt+Tab

* Fri Jul 24 2026 Ekats <ekkekaha@gmail.com> - 1.1.0-1
- Initial RPM packaging
