//! Dark-mode Win32 settings window: sliders, checkboxes, combo box, and a
//! Check Now button, laid out with fixed scaling for DPI.
//!
//! Control changes funnel through `applyFromControls` into the
//! `types.SettingsHost` (live apply + persist), mirroring macos_settings.zig.

const std = @import("std");
const builtin = @import("builtin");
const types = @import("types.zig");
const config = @import("../core/config.zig");
const settings_mod = @import("../core/settings.zig");

const HANDLE = ?*anyopaque;
const HWND = ?*anyopaque;
const HINSTANCE = ?*anyopaque;
const HBRUSH = ?*anyopaque;
const HFONT = ?*anyopaque;
const HDC = ?*anyopaque;
const HKEY = ?*anyopaque;
const WPARAM = usize;
const LPARAM = isize;
const LRESULT = isize;
const DWORD = u32;
const WORD = u16;
const UINT = u32;
const BOOL = i32;
const LPWSTR = [*:0]u16;
const LPCWSTR = [*:0]const u16;

const WM_DESTROY = 0x0002;
const WM_CLOSE = 0x0010;
const WM_COMMAND = 0x0111;
const WM_HSCROLL = 0x0114;
const WM_CTLCOLORSTATIC = 0x0138;
const WM_APP = 0x8000;
const wm_set_status: UINT = WM_APP + 4;

const WS_OVERLAPPEDWINDOW: DWORD = 0x00CF0000;
const WS_VISIBLE: DWORD = 0x10000000;
const WS_CHILD: DWORD = 0x40000000;
const WS_TABSTOP: DWORD = 0x00010000;

const BS_AUTOCHECKBOX: DWORD = 0x3;
const BM_GETCHECK = 0x00F0;
const BM_SETCHECK = 0x00F1;
const BST_CHECKED = 1;
const BN_CLICKED = 0;

const CBS_DROPDOWNLIST: DWORD = 0x3;
const CB_ADDSTRING = 0x0143;
const CB_GETCURSEL = 0x0147;
const CB_SETCURSEL = 0x014E;
const CBN_SELCHANGE = 1;

const TBM_GETPOS = 0x0400;
const TBM_SETRANGE = 0x0406;
const TBM_SETPOS = 0x0405;
const TBS_AUTOTICKS: DWORD = 0x1;
const TB_ENDTRACK = 8;

const SW_HIDE = 0;
const SW_SHOW = 5;

const COLOR_BTNFACE = 15;

const SS_LEFT: DWORD = 0;
const SS_OWNERDRAW = 0xD;

const WM_USER = 0x0400;

const window_w_base: i32 = 460;
const window_h_base: i32 = 500;

const id_interval_slider: WORD = 101;
const id_amplitude_slider: WORD = 102;
const id_check_updates: WORD = 103;
const id_interval_combo: WORD = 104;
const id_check_now: WORD = 105;
const id_autostart: WORD = 106;
const id_start_enabled: WORD = 107;
const id_interval_value: WORD = 108;
const id_amplitude_value: WORD = 109;
const id_status: WORD = 110;

const check_interval_choices = [_]u32{ 6, 12, 24, 48 };

// Dark palette.
const rgb_bg: u32 = 0x202020;
const rgb_text: u32 = 0xE6E6E6;
const rgb_text_dim: u32 = 0x9E9E9E;

var g_hwnd: HWND = null;
var g_host: ?*types.SettingsHost = null;
var g_font: HFONT = null;
var g_font_bold: HFONT = null;
var g_bg_brush: HBRUSH = null;
var g_autostart_supported = true;

var g_interval_value_w: [32]u16 = undefined;
var g_amplitude_value_w: [32]u16 = undefined;
var g_status_w: [96]u16 = undefined;
var g_status_w_len: usize = 0;

extern "kernel32" fn GetModuleHandleW(lpModuleName: ?LPCWSTR) callconv(.c) HINSTANCE;

extern "user32" fn CreateWindowExW(
    dwExStyle: DWORD,
    lpClassName: LPCWSTR,
    lpWindowName: LPCWSTR,
    dwStyle: DWORD,
    x: i32,
    y: i32,
    nWidth: i32,
    nHeight: i32,
    hWndParent: HWND,
    hMenu: HANDLE,
    hInstance: HINSTANCE,
    lpParam: ?*anyopaque,
) callconv(.c) HWND;
extern "user32" fn DestroyWindow(hWnd: HWND) callconv(.c) BOOL;
extern "user32" fn DefWindowProcW(hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) LRESULT;
extern "user32" fn RegisterClassW(lpWndClass: *const WNDCLASSW) callconv(.c) WORD;
extern "user32" fn ShowWindow(hWnd: HWND, nCmdShow: c_int) callconv(.c) BOOL;
extern "user32" fn SendMessageW(hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) LRESULT;
extern "user32" fn GetDlgItem(hDlg: HWND, nIDDlgItem: c_int) callconv(.c) HWND;
extern "user32" fn SetWindowTextW(hWnd: HWND, lpString: LPCWSTR) callconv(.c) BOOL;
extern "user32" fn SetWindowPos(hWnd: HWND, hWndInsertAfter: HWND, x: i32, y: i32, cx: i32, cy: i32, uFlags: UINT) callconv(.c) BOOL;
extern "user32" fn GetDpiForWindow(hWnd: HWND) callconv(.c) UINT;
extern "user32" fn SetForegroundWindow(hWnd: HWND) callconv(.c) BOOL;
extern "user32" fn PostMessageW(hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) BOOL;
extern "user32" fn GetSysColorBrush(nIndex: c_int) callconv(.c) HBRUSH;
extern "user32" fn SetTextColor(hdc: HDC, color: u32) callconv(.c) u32;
extern "user32" fn SetBkColor(hdc: HDC, color: u32) callconv(.c) u32;

extern "gdi32" fn CreateSolidBrush(color: u32) callconv(.c) HBRUSH;
extern "gdi32" fn CreateFontIndirectW(lplf: *const LOGFONTW) callconv(.c) HFONT;
extern "gdi32" fn DeleteObject(obj: ?*anyopaque) callconv(.c) BOOL;

extern "dwmapi" fn DwmSetWindowAttribute(hwnd: HWND, attr: DWORD, value: *const anyopaque, size: DWORD) callconv(.c) i32;
extern "uxtheme" fn SetWindowTheme(hwnd: HWND, subAppName: ?LPCWSTR, subIdList: ?LPCWSTR) callconv(.c) i32;

extern "advapi32" fn RegSetKeyValueW(hKey: HKEY, subKey: LPCWSTR, valueName: LPCWSTR, dwType: DWORD, data: ?*const anyopaque, cbData: DWORD) callconv(.c) i32;
extern "advapi32" fn RegDeleteKeyValueW(hKey: HKEY, subKey: LPCWSTR, valueName: LPCWSTR) callconv(.c) i32;
extern "advapi32" fn RegGetValueW(hKey: HKEY, subKey: LPCWSTR, valueName: LPCWSTR, dwFlags: DWORD, pdwType: ?*DWORD, pvData: ?*anyopaque, pcbData: ?*DWORD) callconv(.c) i32;

extern "kernel32" fn GetModuleFileNameW(hModule: HINSTANCE, lpFilename: LPWSTR, nSize: DWORD) callconv(.c) DWORD;

const HKEY_CURRENT_USER: HKEY = @ptrFromInt(0x80000001);
const REG_SZ: DWORD = 1;
const RRF_RT_REG_SZ: DWORD = 0x2;
const run_key_w = std.unicode.utf8ToUtf16LeStringLiteral("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
const app_value_w = std.unicode.utf8ToUtf16LeStringLiteral("ZigAway");

const WNDPROC = *const fn (hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) LRESULT;

const WNDCLASSW = extern struct {
    style: UINT,
    lpfnWndProc: WNDPROC,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: HINSTANCE,
    hIcon: HANDLE,
    hCursor: HANDLE,
    hbrBackground: HBRUSH,
    lpszMenuName: LPCWSTR,
    lpszClassName: LPCWSTR,
};

const LOGFONTW = extern struct {
    lfHeight: i32,
    lfWidth: i32,
    lfEscapement: i32,
    lfOrientation: i32,
    lfWeight: i32,
    lfItalic: u8,
    lfUnderline: u8,
    lfStrikeOut: u8,
    lfCharSet: u8,
    lfOutPrecision: u8,
    lfClipPrecision: u8,
    lfQuality: u8,
    lfPitchAndFamily: u8,
    lfFaceName: [32]u16,
};

const NONCLIENTMETRICSW = extern struct {
    cbSize: UINT,
    iBorderWidth: i32,
    iScrollWidth: i32,
    iScrollHeight: i32,
    iCaptionWidth: i32,
    iCaptionHeight: i32,
    lfCaptionFont: LOGFONTW,
    iSmCaptionWidth: i32,
    iSmCaptionHeight: i32,
    lfSmCaptionFont: LOGFONTW,
    iMenuWidth: i32,
    iMenuHeight: i32,
    lfMenuFont: LOGFONTW,
    lfStatusFont: LOGFONTW,
    lfMessageFont: LOGFONTW,
    iPaddedBorderWidth: i32,
};

extern "user32" fn SystemParametersInfoW(uiAction: UINT, uiParam: UINT, pvParam: ?*anyopaque, fWinIni: UINT) callconv(.c) BOOL;
const spi_getnonclientmetrics: UINT = 0x0029;

const class_name_w = std.unicode.utf8ToUtf16LeStringLiteral("ZigAwaySettings");
const window_title_w = std.unicode.utf8ToUtf16LeStringLiteral(config.settings_window_title);

fn l16(comptime s: []const u8) LPCWSTR {
    return std.unicode.utf8ToUtf16LeStringLiteral(s).ptr;
}

/// Shows (creating once) the settings window. Must run on the thread that
/// owns the message loop (the tray thread calls us from its wndProc).
pub fn show(hinstance: HINSTANCE, owner: HWND, host: *types.SettingsHost) void {
    g_host = host;
    if (g_hwnd == null) {
        if (create(hinstance, owner) == null) return;
        g_autostart_supported = true;
    }
    syncFromSettings();
    _ = SetForegroundWindow(g_hwnd);
    _ = ShowWindow(g_hwnd, SW_SHOW);
}

/// Status line under Check Now; callable from any thread.
pub fn setStatus(text: ?[]const u8) void {
    if (text) |t| {
        g_status_w_len = utf8ToUtf16Buf(&g_status_w, t);
    } else {
        g_status_w_len = 0;
    }
    if (g_hwnd) |hwnd| _ = PostMessageW(hwnd, wm_set_status, 0, 0);
}

// ---------------------------------------------------------------------------
// Creation
// ---------------------------------------------------------------------------

fn create(hinstance: HINSTANCE, owner: HWND) ?HWND {
    initCommonControls();
    var wc = std.mem.zeroes(WNDCLASSW);
    wc.lpfnWndProc = settingsWndProc;
    wc.hInstance = hinstance;
    wc.lpszClassName = class_name_w.ptr;
    wc.hbrBackground = GetSysColorBrush(COLOR_BTNFACE);
    if (RegisterClassW(&wc) == 0 and GetLastError() != 1410) return null; // 1410 = class already exists

    const scale: f32 = dpiScale(owner);
    const w: i32 = @intFromFloat(@as(f32, window_w_base) * scale);
    const h: i32 = @intFromFloat(@as(f32, window_h_base) * scale);

    const hwnd = CreateWindowExW(
        0,
        class_name_w.ptr,
        window_title_w.ptr,
        WS_OVERLAPPEDWINDOW,
        ~@as(i32, 0) / 4, // roughly centered by the window manager
        ~@as(i32, 0) / 4,
        w,
        h,
        null,
        null,
        hinstance,
        null,
    );
    if (hwnd == null) return null;
    g_hwnd = hwnd;

    // Immersive dark title bar (DWMWA_USE_IMMERSIVE_DARK_MODE = 20).
    const dark: BOOL = 1;
    _ = DwmSetWindowAttribute(hwnd, 20, &dark, @sizeOf(BOOL));

    createFonts(hwnd);
    if (g_bg_brush == null) g_bg_brush = CreateSolidBrush(rgb_bg);

    buildControls(hwnd, hinstance, scale);
    return hwnd;
}

extern "kernel32" fn GetLastError() callconv(.c) DWORD;

const INITCOMMONCONTROLSEX = extern struct {
    dwSize: DWORD,
    dwICC: DWORD,
};
extern "comctl32" fn InitCommonControlsEx(picce: *const INITCOMMONCONTROLSEX) callconv(.c) BOOL;

fn initCommonControls() void {
    const icc = INITCOMMONCONTROLSEX{
        .dwSize = @sizeOf(INITCOMMONCONTROLSEX),
        .dwICC = 0x20 | 0x40 | 0x3F, // bar classes (trackbar), combo, standard
    };
    _ = InitCommonControlsEx(&icc);
}

fn dpiScale(hwnd: HWND) f32 {
    const dpi = GetDpiForWindow(hwnd);
    if (dpi == 0) return 1.0;
    return @as(f32, @floatFromInt(dpi)) / 96.0;
}

fn createFonts(hwnd: HWND) void {
    if (g_font != null) return;
    var ncm = std.mem.zeroes(NONCLIENTMETRICSW);
    ncm.cbSize = @sizeOf(NONCLIENTMETRICSW);
    if (SystemParametersInfoW(spi_getnonclientmetrics, @sizeOf(NONCLIENTMETRICSW), &ncm, 0) != 0) {
        g_font = CreateFontIndirectW(&ncm.lfMessageFont);
        var bold = ncm.lfMessageFont;
        bold.lfWeight = 700;
        g_font_bold = CreateFontIndirectW(&bold);
    }
    _ = hwnd;
}

const Layout = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

fn scaleLayout(l: Layout, scale: f32) Layout {
    return .{
        .x = @intFromFloat(@as(f32, @floatFromInt(l.x)) * scale),
        .y = @intFromFloat(@as(f32, @floatFromInt(l.y)) * scale),
        .w = @intFromFloat(@as(f32, @floatFromInt(l.w)) * scale),
        .h = @intFromFloat(@as(f32, @floatFromInt(l.h)) * scale),
    };
}

fn buildControls(hwnd: HWND, hinstance: HINSTANCE, scale: f32) void {
    const pad: i32 = 24;
    const label_w: i32 = 130;
    const slider_w: i32 = 170;
    const value_w: i32 = 56;

    var y: i32 = pad;
    // --- Jiggler ----------------------------------------------------------
    _ = addGroupLabel(hwnd, hinstance, config.settings_group_jiggler, .{ .x = pad, .y = y, .w = 300, .h = 20 }, scale);
    y += 30;

    _ = addStatic(hwnd, hinstance, config.settings_interval_label, .{ .x = pad, .y = y, .w = label_w, .h = 20 }, scale, rgb_text);
    _ = addChild(hwnd, hinstance, l16("msctls_trackbar32"), "", .{ .x = pad + label_w, .y = y - 4, .w = slider_w, .h = 28 }, scale, WS_CHILD | WS_VISIBLE | TBS_AUTOTICKS, id_interval_slider, true);
    _ = addStaticControl(hwnd, hinstance, .{ .x = pad + label_w + slider_w + 8, .y = y, .w = value_w, .h = 20 }, scale, id_interval_value);
    y += 30;

    _ = addStatic(hwnd, hinstance, config.settings_amplitude_label, .{ .x = pad, .y = y, .w = label_w, .h = 20 }, scale, rgb_text);
    _ = addChild(hwnd, hinstance, l16("msctls_trackbar32"), "", .{ .x = pad + label_w, .y = y - 4, .w = slider_w, .h = 28 }, scale, WS_CHILD | WS_VISIBLE | TBS_AUTOTICKS, id_amplitude_slider, true);
    _ = addStaticControl(hwnd, hinstance, .{ .x = pad + label_w + slider_w + 8, .y = y, .w = value_w, .h = 20 }, scale, id_amplitude_value);
    y += 40;

    // --- Updates ----------------------------------------------------------
    _ = addGroupLabel(hwnd, hinstance, config.settings_group_updates, .{ .x = pad, .y = y, .w = 300, .h = 20 }, scale);
    y += 30;

    _ = addCheckbox(hwnd, hinstance, config.settings_check_updates_label, .{ .x = pad, .y = y, .w = 380, .h = 22 }, scale, id_check_updates);
    y += 30;

    _ = addStatic(hwnd, hinstance, config.settings_check_interval_label, .{ .x = pad, .y = y, .w = label_w, .h = 20 }, scale, rgb_text);
    const combo = addChild(hwnd, hinstance, l16("COMBOBOX"), "", .{ .x = pad + label_w, .y = y - 4, .w = 100, .h = 200 }, scale, WS_CHILD | WS_VISIBLE | WS_TABSTOP | CBS_DROPDOWNLIST, id_interval_combo, true);
    var buf: [32]u16 = undefined;
    for (check_interval_choices) |hours| {
        var nbuf: [32]u8 = undefined;
        const text = std.fmt.bufPrint(&nbuf, "{d} h", .{hours}) catch continue;
        const n = utf8ToUtf16Buf(&buf, text);
        _ = SendMessageW(combo, CB_ADDSTRING, 0, @intCast(@intFromPtr(buf[0..n :0].ptr)));
    }
    y += 30;

    _ = addChild(hwnd, hinstance, l16("BUTTON"), config.settings_check_now_label, .{ .x = pad, .y = y, .w = 100, .h = 26 }, scale, WS_CHILD | WS_VISIBLE | WS_TABSTOP, id_check_now, true);
    _ = addStaticControl(hwnd, hinstance, .{ .x = pad + 110, .y = y + 4, .w = 280, .h = 20 }, scale, id_status);
    y += 40;

    // --- General ----------------------------------------------------------
    _ = addGroupLabel(hwnd, hinstance, config.settings_group_general, .{ .x = pad, .y = y, .w = 300, .h = 20 }, scale);
    y += 30;

    _ = addCheckbox(hwnd, hinstance, config.settings_autostart_label, .{ .x = pad, .y = y, .w = 380, .h = 22 }, scale, id_autostart);
    y += 28;
    _ = addCheckbox(hwnd, hinstance, config.settings_start_enabled_label, .{ .x = pad, .y = y, .w = 380, .h = 22 }, scale, id_start_enabled);
}

fn addGroupLabel(hwnd: HWND, hinstance: HINSTANCE, text: []const u8, layout: Layout, scale: f32) void {
    const ctrl = addStatic(hwnd, hinstance, text, layout, scale, rgb_text_dim);
    if (g_font_bold != null) _ = SendMessageW(ctrl, 0x0030, @intCast(@intFromPtr(g_font_bold)), 0); // WM_SETFONT
}

fn addStatic(hwnd: HWND, hinstance: HINSTANCE, text: []const u8, layout: Layout, scale: f32, color: u32) HWND {    _ = color;
    const l = scaleLayout(layout, scale);
    var wbuf: [128]u16 = undefined;
    const n = utf8ToUtf16Buf(&wbuf, text);
    return CreateWindowExW(0, l16("STATIC"), wbuf[0..n :0].ptr, WS_CHILD | WS_VISIBLE | SS_LEFT, l.x, l.y, l.w, l.h, hwnd, null, hinstance, null);
}

/// Static control whose text is updated at runtime (value labels, status).
fn addStaticControl(hwnd: HWND, hinstance: HINSTANCE, layout: Layout, scale: f32, id: WORD) HWND {
    const l = scaleLayout(layout, scale);
    return CreateWindowExW(0, l16("STATIC"), l16(""), WS_CHILD | WS_VISIBLE | SS_LEFT, l.x, l.y, l.w, l.h, hwnd, @ptrFromInt(@as(usize, id)), hinstance, null);
}

fn addCheckbox(hwnd: HWND, hinstance: HINSTANCE, text: []const u8, layout: Layout, scale: f32, id: WORD) HWND {
    const l = scaleLayout(layout, scale);
    var wbuf: [128]u16 = undefined;
    const n = utf8ToUtf16Buf(&wbuf, text);
    const ctrl = CreateWindowExW(0, l16("BUTTON"), wbuf[0..n :0].ptr, WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_AUTOCHECKBOX, l.x, l.y, l.w, l.h, hwnd, @ptrFromInt(@as(usize, id)), hinstance, null);
    if (g_font != null) _ = SendMessageW(ctrl, 0x0030, @intCast(@intFromPtr(g_font)), 0);
    _ = SetWindowTheme(ctrl, l16("DarkMode_Explorer"), null);
    return ctrl;
}

fn addChild(hwnd: HWND, hinstance: HINSTANCE, class_w: LPCWSTR, text: []const u8, layout: Layout, scale: f32, style: DWORD, id: WORD, theme_dark: bool) HWND {
    const l = scaleLayout(layout, scale);
    var wbuf: [128]u16 = undefined;
    const n = utf8ToUtf16Buf(&wbuf, text);
    const ctrl = CreateWindowExW(0, class_w, wbuf[0..n :0].ptr, style, l.x, l.y, l.w, l.h, hwnd, @ptrFromInt(@as(usize, id)), hinstance, null);
    if (g_font != null) _ = SendMessageW(ctrl, 0x0030, @intCast(@intFromPtr(g_font)), 0); // WM_SETFONT
    if (theme_dark) _ = SetWindowTheme(ctrl, l16("DarkMode_Explorer"), null);
    return ctrl;
}

// ---------------------------------------------------------------------------
// Window procedure
// ---------------------------------------------------------------------------

fn settingsWndProc(hwnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) LRESULT {
    switch (msg) {
        WM_CTLCOLORSTATIC => {
            const hdc: HDC = @ptrFromInt(wParam);
            _ = SetTextColor(hdc, rgb_text);
            _ = SetBkColor(hdc, rgb_bg);
            if (g_bg_brush) |brush| return @bitCast(@intFromPtr(brush));
            return 0;
        },
        WM_HSCROLL => {
            const src: HWND = @ptrFromInt(@as(usize, @bitCast(lParam)));
            const id = controlIdOf(src);
            const code: u32 = @truncate(wParam);
            updateValueLabels();
            if (code == TB_ENDTRACK and (id == id_interval_slider or id == id_amplitude_slider)) {
                applyFromControls();
            }
            return 0;
        },        WM_COMMAND => {
            const id: WORD = @truncate(wParam);
            const code: u32 = @truncate(wParam >> 16);
            const clicked = code == BN_CLICKED;
            if (clicked and (id == id_check_updates or id == id_autostart or id == id_start_enabled or id == id_check_now)) {
                if (id == id_check_now) {
                    setStatus("Checking for updates...");
                    if (g_host) |host| host.onCheckUpdatesFn(host.ctx);
                } else {
                    applyFromControls();
                }
            } else if (code == CBN_SELCHANGE and id == id_interval_combo) {
                applyFromControls();
            }
            return 0;
        },
        wm_set_status => {
            const status = GetDlgItem(hwnd, id_status);
            if (g_status_w_len == 0) {
                _ = SetWindowTextW(status, l16(""));
            } else {
                _ = SetWindowTextW(status, g_status_w[0..g_status_w_len :0].ptr);
            }
            return 0;
        },
        WM_CLOSE => {
            // Keep the window alive; just hide it so state survives reopen.
            _ = ShowWindow(hwnd, SW_HIDE);
            return 0;
        },
        WM_DESTROY => {
            g_hwnd = null;
            return 0;
        },
        else => return DefWindowProcW(hwnd, msg, wParam, lParam),
    }
    return 0;
}

fn controlIdOf(hwnd_ctrl: HWND) i32 {
    if (hwnd_ctrl == null) return -1;
    return GetDlgCtrlID(hwnd_ctrl);
}

extern "user32" fn GetDlgCtrlID(hWnd: HWND) callconv(.c) i32;

// ---------------------------------------------------------------------------
// Value plumbing
// ---------------------------------------------------------------------------

fn utf8ToUtf16Buf(dest: []u16, text: []const u8) usize {
    var n: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (it.nextCodepoint()) |cp| {
        if (n + 2 >= dest.len) break;
        if (cp < 0x10000) {
            dest[n] = @intCast(cp);
            n += 1;
        } else {
            const v = cp - 0x10000;
            dest[n] = @intCast(0xD800 + (v >> 10));
            dest[n + 1] = @intCast(0xDC00 + (v & 0x3FF));
            n += 2;
        }
    }
    dest[n] = 0;
    return n;
}

fn sliderPos(id: WORD) i32 {
    const hwnd = GetDlgItem(g_hwnd, id);
    if (hwnd == null) return 0;
    return @intCast(SendMessageW(hwnd, TBM_GETPOS, 0, 0));
}

fn checkboxOn(id: WORD) bool {
    const hwnd = GetDlgItem(g_hwnd, id);
    if (hwnd == null) return false;
    return SendMessageW(hwnd, BM_GETCHECK, 0, 0) == BST_CHECKED;
}

fn comboChoice(id: WORD) u32 {
    const hwnd = GetDlgItem(g_hwnd, id);
    if (hwnd == null) return settings_mod.default_check_interval_hours;
    const idx = SendMessageW(hwnd, CB_GETCURSEL, 0, 0);
    if (idx < 0 or idx >= check_interval_choices.len) return settings_mod.default_check_interval_hours;
    return check_interval_choices[@intCast(idx)];
}

fn updateValueLabels() void {
    const interval = sliderPos(id_interval_slider);
    const amplitude = sliderPos(id_amplitude_slider);
    var nbuf: [32]u8 = undefined;
    if (GetDlgItem(g_hwnd, id_interval_value)) |v| {
        const text = std.fmt.bufPrint(&nbuf, "{d} ms", .{interval}) catch return;
        var wbuf: [32]u16 = undefined;
        const n = utf8ToUtf16Buf(&wbuf, text);
        _ = SetWindowTextW(v, wbuf[0..n :0].ptr);
    }
    if (GetDlgItem(g_hwnd, id_amplitude_value)) |v| {
        const text = std.fmt.bufPrint(&nbuf, "{d} px", .{amplitude}) catch return;
        var wbuf: [32]u16 = undefined;
        const n = utf8ToUtf16Buf(&wbuf, text);
        _ = SetWindowTextW(v, wbuf[0..n :0].ptr);
    }
}

/// Pushes the current control values into the host (live apply + persist).
fn applyFromControls() void {
    const host = g_host orelse return;
    var autostart = checkboxOn(id_autostart);
    if (autostart != autostartGet()) {
        if (!autostartSet(autostart)) {
            autostart = !autostart;
            const box = GetDlgItem(g_hwnd, id_autostart);
            _ = SendMessageW(box, BM_SETCHECK, if (autostart) BST_CHECKED else 0, 0);
        }
    }
    const s = settings_mod.Settings{
        .interval_ms = @intCast(sliderPos(id_interval_slider)),
        .amplitude_px = sliderPos(id_amplitude_slider),
        .check_updates = checkboxOn(id_check_updates),
        .check_interval_hours = comboChoice(id_interval_combo),
        .autostart = autostart,
        .start_enabled = checkboxOn(id_start_enabled),
    };
    host.onApplyFn(host.ctx, s.clamp());
}

/// Reflects current settings (and OS autostart state) into the controls.
fn syncFromSettings() void {
    const host = g_host orelse return;
    const s = host.getSettingsFn(host.ctx);

    const interval = GetDlgItem(g_hwnd, id_interval_slider);
    _ = SendMessageW(interval, TBM_SETRANGE, 1, (@as(LPARAM, settings_mod.max_interval_ms) << 16) | settings_mod.min_interval_ms);
    _ = SendMessageW(interval, TBM_SETPOS, 1, @intCast(s.interval_ms));

    const amplitude = GetDlgItem(g_hwnd, id_amplitude_slider);
    _ = SendMessageW(amplitude, TBM_SETRANGE, 1, (@as(LPARAM, settings_mod.max_amplitude_px) << 16) | settings_mod.min_amplitude_px);
    _ = SendMessageW(amplitude, TBM_SETPOS, 1, s.amplitude_px);

    const check = GetDlgItem(g_hwnd, id_check_updates);
    _ = SendMessageW(check, BM_SETCHECK, if (s.check_updates) BST_CHECKED else 0, 0);

    const combo = GetDlgItem(g_hwnd, id_interval_combo);
    var sel: isize = 0;
    for (check_interval_choices, 0..) |hours, i| {
        if (hours == s.check_interval_hours) sel = @intCast(i);
    }
    _ = SendMessageW(combo, CB_SETCURSEL, @intCast(sel), 0);

    const auto = GetDlgItem(g_hwnd, id_autostart);
    _ = SendMessageW(auto, BM_SETCHECK, if (autostartGet()) BST_CHECKED else 0, 0);

    const start = GetDlgItem(g_hwnd, id_start_enabled);
    _ = SendMessageW(start, BM_SETCHECK, if (s.start_enabled) BST_CHECKED else 0, 0);

    updateValueLabels();
}

// ---------------------------------------------------------------------------
// Autostart via HKCU\...\Run
// ---------------------------------------------------------------------------

fn autostartGet() bool {
    return RegGetValueW(HKEY_CURRENT_USER, run_key_w.ptr, app_value_w.ptr, RRF_RT_REG_SZ, null, null, null) == 0;
}

fn autostartSet(enable: bool) bool {
    if (!enable) {
        const rc = RegDeleteKeyValueW(HKEY_CURRENT_USER, run_key_w.ptr, app_value_w.ptr);
        return rc == 0 or rc == 2; // 2 = value already absent
    }
    var path_w: [1024:0]u16 = undefined;
    const n = GetModuleFileNameW(null, &path_w, path_w.len);
    if (n == 0 or n >= path_w.len) return false;
    // Quote the path so spaces survive the Run command line parsing.
    var quoted: [1028]u16 = undefined;
    quoted[0] = '"';
    @memcpy(quoted[1 .. 1 + n], path_w[0..n]);
    quoted[1 + n] = '"';
    const bytes: DWORD = @intCast((n + 2) * 2);
    return RegSetKeyValueW(HKEY_CURRENT_USER, run_key_w.ptr, app_value_w.ptr, REG_SZ, &quoted, bytes) == 0;
}

comptime {
    if (builtin.os.tag != .windows) @compileError("windows_settings.zig is Windows-only");
}
