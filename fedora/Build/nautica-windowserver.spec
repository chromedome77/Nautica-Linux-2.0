%global debug_package %{nil}
%global _build_id_links none
Name:           nautica-windowserver
Version:        0.20.3
Release:        1.171.2%{?dist}
Summary:        Private Wayland compositor for Nautica Linux 2.0
License:        GPL-2.0-only
URL:            https://github.com/chromedome77/Nautica-Linux-2.0
Source0:        labwc-%{version}.tar.gz
Source1:        nautica-patches.tar.gz
ExclusiveArch:  x86_64
BuildRequires:  gcc, ninja-build, meson, git-core, pkgconf-pkg-config
BuildRequires:  wlroots-devel, wayland-devel, wayland-protocols-devel, libinput-devel
BuildRequires:  libxml2-devel, librsvg2-devel, libsfdo-devel, xorg-x11-server-Xwayland-devel
BuildRequires:  libxkbcommon-devel, pixman-devel, cairo-devel, pango-devel, libpng-devel
BuildRequires:  libXcursor-devel, libxcb-devel, xcb-util-wm-devel, xcb-util-errors-devel
Requires:       wlroots >= 0.20.2
Requires:       libc.so.6()(64bit)
Requires:       libc.so.6(GLIBC_2.14)(64bit)
Requires:       libc.so.6(GLIBC_2.17)(64bit)
Requires:       libc.so.6(GLIBC_2.2.5)(64bit)
Requires:       libc.so.6(GLIBC_2.28)(64bit)
Requires:       libc.so.6(GLIBC_2.3)(64bit)
Requires:       libc.so.6(GLIBC_2.33)(64bit)
Requires:       libc.so.6(GLIBC_2.34)(64bit)
Requires:       libc.so.6(GLIBC_2.38)(64bit)
Requires:       libc.so.6(GLIBC_2.7)(64bit)
Requires:       libc.so.6(GLIBC_2.9)(64bit)
Requires:       libcairo.so.2()(64bit)
Requires:       libglib-2.0.so.0()(64bit)
Requires:       libgobject-2.0.so.0()(64bit)
Requires:       libinput.so.10()(64bit)
Requires:       libinput.so.10(LIBINPUT_0.12.0)(64bit)
Requires:       libinput.so.10(LIBINPUT_0.14.0)(64bit)
Requires:       libinput.so.10(LIBINPUT_0.19.0)(64bit)
Requires:       libinput.so.10(LIBINPUT_0.21.0)(64bit)
Requires:       libinput.so.10(LIBINPUT_1.1)(64bit)
Requires:       libinput.so.10(LIBINPUT_1.2)(64bit)
Requires:       libinput.so.10(LIBINPUT_1.23)(64bit)
Requires:       libinput.so.10(LIBINPUT_1.26)(64bit)
Requires:       libinput.so.10(LIBINPUT_1.28)(64bit)
Requires:       libinput.so.10(LIBINPUT_1.4)(64bit)
Requires:       libinput.so.10(LIBINPUT_1.5)(64bit)
Requires:       libm.so.6()(64bit)
Requires:       libm.so.6(GLIBC_2.2.5)(64bit)
Requires:       libm.so.6(GLIBC_2.29)(64bit)
Requires:       libm.so.6(GLIBC_2.38)(64bit)
Requires:       libpango-1.0.so.0()(64bit)
Requires:       libpangocairo-1.0.so.0()(64bit)
Requires:       libpixman-1.so.0()(64bit)
Requires:       libpng16.so.16()(64bit)
Requires:       libpng16.so.16(PNG16_0)(64bit)
Requires:       librsvg-2.so.2()(64bit)
Requires:       libsfdo-basedir.so.0()(64bit)
Requires:       libsfdo-desktop.so.0()(64bit)
Requires:       libsfdo-icon.so.0()(64bit)
Requires:       libwayland-client.so.0()(64bit)
Requires:       libwayland-server.so.0()(64bit)
Requires:       libwlroots-0.20.so()(64bit)
Requires:       libxcb-ewmh.so.2()(64bit)
Requires:       libxcb.so.1()(64bit)
Requires:       libxkbcommon.so.0()(64bit)
Requires:       libxkbcommon.so.0(V_0.5.0)(64bit)
Requires:       libxkbcommon.so.0(V_0.8.0)(64bit)
Requires:       libxkbcommon.so.0(V_1.0.0)(64bit)
Requires:       libxml2.so.16()(64bit)
Requires:       rtld(GNU_HASH)
%description
Private labwc with Nautica's window placement, drag, clipboard and frame
changes. It coexists with the system compositor and registers no sessions.

%prep
echo "1e70a5b74f149c5b47da76063dbdf967c44b2d7b6e94d3fdf65f70fc252f65c9  %{SOURCE0}" | sha256sum -c -
tar -xzf %{SOURCE0}
mkdir nautica
tar -C nautica -xzf %{SOURCE1}
cd labwc-%{version}
git apply --no-index --whitespace=nowarn ../nautica/panes.patch
# Several title-bar hunks have no surrounding context in this pinned tree.
git apply --no-index --unidiff-zero --whitespace=nowarn ../nautica/frames.patch
git apply --no-index --whitespace=nowarn ../nautica/file-drag.patch
git apply --no-index --whitespace=nowarn ../nautica/app-clipboard.patch
cp ../nautica/*.c src/

%build
cd labwc-%{version}
meson setup build . --buildtype=release --wrap-mode=nodownload -Dxwayland=enabled -Dman-pages=disabled -Dwerror=false
ninja -C build labwc
strip build/labwc

%install
install -Dm755 labwc-%{version}/build/labwc %{buildroot}%{_libexecdir}/nautica-linux-2.0/labwc

%check
%{buildroot}%{_libexecdir}/nautica-linux-2.0/labwc --version
! ldd %{buildroot}%{_libexecdir}/nautica-linux-2.0/labwc | grep 'not found'

%files
%license labwc-%{version}/LICENSE
%doc nautica/README.md
%{_libexecdir}/nautica-linux-2.0

%changelog
* Wed Dec 30 2026 Local Build <local@localhost> - 0.20.3-1.171.2
- Build private Nautica compositor and accept pointerless Wayland seats
