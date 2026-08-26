const std = @import("std");
const types = @import("types.zig");
const config = @import("../core/config.zig");
const windows_settings = @import("windows_settings.zig");

const app_class_name = "ZigAwayTray";
const menu_toggle_label = "Toggle";
const menu_quit_label = "Quit";
const tooltip_enabled = "Enabled";
const tooltip_disabled = "Disabled";

const HANDLE = ?*anyopaque;
const HWND = ?*anyopaque;
const HICON = ?*anyopaque;
const HMENU = ?*anyopaque;
const HINSTANCE = ?*anyopaque;
const WPARAM = usize;
const LPARAM = isize;
const LRESULT = isize;
const DWORD = u32;
const WORD = u16;
const UINT = u32;
const BOOL = i32;
const LPWSTR = [*:0]u16;
const LPCWSTR = [*:0]const u16;

const WM_NULL = 0x0000;
const WM_DESTROY = 0x0002;
const WM_LBUTTONUP = 0x0202;
const WM_RBUTTONUP = 0x0205;
const WM_APP = 0x8000;
const WM_HOTKEY = 0x0312;
const WM_HSCROLL = 0x0114;
const WM_CTLCOLORSTATIC = 0x0138;
const WM_CLOSE = 0x0010;
const WM_COMMAND = 0x0111;

const tray_callback_msg: UINT = WM_APP + 1;
/// Posted from any thread to apply the pending tray-menu notice text.
const apply_notice_msg: UINT = WM_APP + 2;
const hotkey_id: i32 = 1;
const menu_toggle_id: i32 = 1;
const menu_quit_id: i32 = 2;
const menu_notice_id: i32 = 3;
const menu_check_id: i32 = 4;
const menu_settings_id: i32 = 5;
const tray_icon_id: UINT = 1;

const NIM_ADD: DWORD = 0;
const NIM_MODIFY: DWORD = 1;
const NIM_DELETE: DWORD = 2;

const NIF_MESSAGE: UINT = 0x1;
const NIF_ICON: UINT = 0x2;
const NIF_TIP: UINT = 0x4;

const MF_STRING: UINT = 0x0;
const MF_SEPARATOR: UINT = 0x800;
const MF_BYCOMMAND: UINT = 0x0;
const MF_BYPOSITION: UINT = 0x400;

const MIIM_ID: UINT = 0x1;
const MIIM_STRING: UINT = 0x40;

const TPM_RIGHTBUTTON: UINT = 0x2;
const TPM_RETURNCMD: UINT = 0x100;

const MOD_ALT: UINT = 0x1;
const MOD_SHIFT: UINT = 0x4;

const WS_OVERLAPPED: DWORD = 0x00000000;

const POINT = extern struct {
    x: i32,
    y: i32,
};

const RECT = extern struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
};

const GUID = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,
};

const NOTIFY_UNION = extern union {
    uTimeout: u32,
    uVersion: u32,
};

const NOTIFYICONDATAW = extern struct {
    cbSize: DWORD,
    hWnd: HWND,
    uID: UINT,
    uFlags: UINT,
    uCallbackMessage: UINT,
    hIcon: HICON,
    szTip: [128]u16,
    dwState: DWORD,
    dwStateMask: DWORD,
    szInfo: [256]u16,
    dummy_union: NOTIFY_UNION,
    szInfoTitle: [64]u16,
    dwInfoFlags: DWORD,
    guidItem: GUID,
    hBalloonIcon: HICON,
};

const WNDPROC = *const fn (hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) LRESULT;

const WNDCLASSW = extern struct {
    style: UINT,
    lpfnWndProc: WNDPROC,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: HINSTANCE,
    hIcon: HICON,
    hCursor: HANDLE,
    hbrBackground: HANDLE,
    lpszMenuName: LPCWSTR,
    lpszClassName: LPCWSTR,
};

const MSG = extern struct {
    hwnd: HWND,
    message: UINT,
    wParam: WPARAM,
    lParam: LPARAM,
    time: DWORD,
    pt: POINT,
    lPrivate: DWORD,
};

const MENUITEMINFOW = extern struct {
    cbSize: UINT,
    fMask: UINT,
    fType: UINT,
    fState: UINT,
    wID: UINT,
    hSubMenu: HMENU,
    hbmpChecked: ?*anyopaque,
    hbmpUnchecked: ?*anyopaque,
    dwItemData: usize,
    dwTypeData: LPWSTR,
    cch: UINT,
    hbmpItem: ?*anyopaque,
};

extern "kernel32" fn GetModuleHandleW(lpModuleName: ?LPCWSTR) callconv(.c) HINSTANCE;

extern "user32" fn RegisterClassW(lpWndClass: *const WNDCLASSW) callconv(.c) WORD;
extern "user32" fn UnregisterClassW(lpClassName: LPCWSTR, hInstance: HINSTANCE) callconv(.c) WORD;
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
    hMenu: HMENU,
    hInstance: HINSTANCE,
    lpParam: ?*anyopaque,
) callconv(.c) HWND;
extern "user32" fn DestroyWindow(hWnd: HWND) callconv(.c) BOOL;
extern "user32" fn DefWindowProcW(hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) LRESULT;
extern "user32" fn GetMessageW(lpMsg: *MSG, hWnd: HWND, wMsgFilterMin: UINT, wMsgFilterMax: UINT) callconv(.c) i32;
extern "user32" fn TranslateMessage(lpMsg: *const MSG) callconv(.c) BOOL;
extern "user32" fn DispatchMessageW(lpMsg: *const MSG) callconv(.c) LRESULT;
extern "user32" fn PostQuitMessage(nExitCode: i32) callconv(.c) void;
extern "user32" fn PostMessageW(hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) BOOL;
extern "user32" fn RegisterHotKey(hWnd: HWND, id: i32, fsModifiers: UINT, vk: UINT) callconv(.c) BOOL;
extern "user32" fn UnregisterHotKey(hWnd: HWND, id: i32) callconv(.c) BOOL;
extern "user32" fn CreateIconFromResourceEx(
    presbits: [*]const u8,
    dwResSize: DWORD,
    fIcon: BOOL,
    dwVer: DWORD,
    cxDesired: i32,
    cyDesired: i32,
    fuFlags: UINT,
) callconv(.c) HICON;
extern "user32" fn DestroyIcon(hIcon: HICON) callconv(.c) BOOL;
extern "user32" fn SetForegroundWindow(hWnd: HWND) callconv(.c) BOOL;
extern "user32" fn GetCursorPos(lpPoint: *POINT) callconv(.c) BOOL;
extern "user32" fn SetCursorPos(x: i32, y: i32) callconv(.c) BOOL;
extern "user32" fn TrackPopupMenu(
    hMenu: HMENU,
    uFlags: UINT,
    x: i32,
    y: i32,
    nReserved: i32,
    hWnd: HWND,
    prcRect: ?*const RECT,
) callconv(.c) i32;
extern "user32" fn CreatePopupMenu() callconv(.c) HMENU;
extern "user32" fn AppendMenuW(hMenu: HMENU, uFlags: UINT, uIDNewItem: usize, lpNewItem: ?LPCWSTR) callconv(.c) BOOL;
extern "user32" fn DestroyMenu(hMenu: HMENU) callconv(.c) BOOL;
extern "user32" fn InsertMenuItemW(hMenu: HMENU, uItem: UINT, fByPosition: BOOL, lpmii: *const MENUITEMINFOW) callconv(.c) BOOL;
extern "user32" fn RemoveMenu(hMenu: HMENU, uPosition: UINT, uFlags: UINT) callconv(.c) BOOL;

extern "shell32" fn ShellExecuteW(hwnd: HWND, lpVerb: ?LPCWSTR, lpFile: LPCWSTR, lpParameters: ?LPCWSTR, lpDirectory: ?LPCWSTR, nShow: c_int) callconv(.c) isize;

extern "shell32" fn Shell_NotifyIconW(dwMessage: DWORD, lpData: *NOTIFYICONDATAW) callconv(.c) BOOL;

const icon_on_png = @embedFile("iconon-white.png");
const icon_off_png = @embedFile("iconoff-white.png");

/// `CreateIconFromResourceEx` accepts raw PNG data, but requires the buffer
/// to be DWORD-aligned — `@embedFile` only guarantees byte alignment, so the
/// bytes are copied to an aligned stack buffer first.
fn pngToIcon(comptime png: []const u8) HICON {
    var buf: [png.len]u8 align(4) = undefined;
    @memcpy(&buf, png);
    return CreateIconFromResourceEx(&buf, @intCast(png.len), 1, 0x00030000, 32, 32, 0);
}

const class_name_w = std.unicode.utf8ToUtf16LeStringLiteral(app_class_name);
const toggle_label_w = std.unicode.utf8ToUtf16LeStringLiteral(menu_toggle_label);
const quit_label_w = std.unicode.utf8ToUtf16LeStringLiteral(menu_quit_label);
const check_label_w = std.unicode.utf8ToUtf16LeStringLiteral(config.menu_check_updates_label);
const settings_label_w = std.unicode.utf8ToUtf16LeStringLiteral(config.menu_settings_label);
const open_verb_w = std.unicode.utf8ToUtf16LeStringLiteral("open");
const tip_enabled_w = std.unicode.utf8ToUtf16LeStringLiteral(tooltip_enabled);
const tip_disabled_w = std.unicode.utf8ToUtf16LeStringLiteral(tooltip_disabled);

/// Notice text staged by `noticeSetImpl` (any thread) and consumed by
/// `applyNotice` on the message-loop thread.
var g_notice_w: [128]u16 = undefined;
var g_notice_w_len: usize = 0;

/// Decodes UTF-8 into `dest` (NUL-terminated); returns the length written.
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

var g_self: ?*Instance = null;

const Instance = struct {
    hwnd: HWND,
    menu: HMENU,
    nid: NOTIFYICONDATAW,
    icon_on: HICON,
    icon_off: HICON,
    hinstance: HINSTANCE,
    enabled: bool,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
    on_settings: *const fn () void,
    on_check_updates: *const fn () void,
    on_open_releases: *const fn () void,
    settings_host: types.SettingsHost,
};

pub const InitOptions = struct {
    gpa: std.mem.Allocator,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
    on_settings: *const fn () void,
    on_check_updates: *const fn () void,
    on_open_releases: *const fn () void,
    settings_host: types.SettingsHost,
};

pub const Platform = struct {
    gpa: std.mem.Allocator,
    mover: types.MouseMover,
    tray: types.TrayController,
    notice: types.MenuNotice,
    inst: *Instance,

    pub fn init(opts: InitOptions) !Platform {
        const hinstance = GetModuleHandleW(null) orelse return error.GetModuleHandleFailed;

        var wc = std.mem.zeroes(WNDCLASSW);
        wc.lpfnWndProc = wndProc;
        wc.hInstance = hinstance;
        wc.lpszClassName = class_name_w;
        if (RegisterClassW(&wc) == 0) return error.RegisterClassFailed;
        errdefer _ = UnregisterClassW(class_name_w, hinstance);

        const inst = try opts.gpa.create(Instance);
        errdefer opts.gpa.destroy(inst);
        inst.* = .{
            .hwnd = null,
            .menu = null,
            .nid = std.mem.zeroes(NOTIFYICONDATAW),
            .icon_on = null,
            .icon_off = null,
            .hinstance = hinstance,
            .enabled = false,
            .on_toggle = opts.on_toggle,
            .on_quit = opts.on_quit,
            .on_settings = opts.on_settings,
            .on_check_updates = opts.on_check_updates,
            .on_open_releases = opts.on_open_releases,
            .settings_host = opts.settings_host,
        };
        g_self = inst;
        errdefer if (g_self == inst) {
            g_self = null;
        };

        inst.icon_on = pngToIcon(icon_on_png) orelse return error.CreateIconFailed;
        errdefer _ = DestroyIcon(inst.icon_on);
        inst.icon_off = pngToIcon(icon_off_png) orelse return error.CreateIconFailed;
        errdefer _ = DestroyIcon(inst.icon_off);

        inst.menu = CreatePopupMenu();
        if (inst.menu == null) return error.CreatePopupMenuFailed;
        errdefer _ = DestroyMenu(inst.menu);
        if (AppendMenuW(inst.menu, MF_STRING, @intCast(menu_toggle_id), toggle_label_w) == 0) return error.AppendMenuFailed;
        if (AppendMenuW(inst.menu, MF_SEPARATOR, 0, null) == 0) return error.AppendMenuFailed;
        if (AppendMenuW(inst.menu, MF_STRING, @intCast(menu_check_id), check_label_w) == 0) return error.AppendMenuFailed;
        if (AppendMenuW(inst.menu, MF_STRING, @intCast(menu_settings_id), settings_label_w) == 0) return error.AppendMenuFailed;
        if (AppendMenuW(inst.menu, MF_SEPARATOR, 0, null) == 0) return error.AppendMenuFailed;
        if (AppendMenuW(inst.menu, MF_STRING, @intCast(menu_quit_id), quit_label_w) == 0) return error.AppendMenuFailed;

        inst.hwnd = CreateWindowExW(WS_OVERLAPPED, class_name_w, class_name_w, WS_OVERLAPPED, 0, 0, 0, 0, null, null, hinstance, null);
        if (inst.hwnd == null) return error.CreateWindowFailed;
        errdefer _ = DestroyWindow(inst.hwnd);

        inst.nid.cbSize = @sizeOf(NOTIFYICONDATAW);
        inst.nid.hWnd = inst.hwnd;
        inst.nid.uID = tray_icon_id;
        inst.nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
        inst.nid.uCallbackMessage = tray_callback_msg;
        inst.nid.hIcon = inst.icon_off;
        copyTip(inst.nid.szTip[0..], tip_disabled_w);

        if (Shell_NotifyIconW(NIM_ADD, &inst.nid) == 0) return error.ShellNotifyIconFailed;
        errdefer _ = Shell_NotifyIconW(NIM_DELETE, &inst.nid);

        if (RegisterHotKey(inst.hwnd, hotkey_id, MOD_ALT | MOD_SHIFT, 'J') == 0) return error.RegisterHotKeyFailed;

        return .{
            .gpa = opts.gpa,
            .mover = .{ .ctx = inst, .getPosFn = getPosImpl, .moveToFn = moveToImpl },
            .tray = .{ .ctx = inst, .setEnabledFn = setEnabledImpl },
            .notice = .{ .ctx = inst, .setNoticeFn = noticeSetImpl },
            .inst = inst,
        };
    }

    pub fn deinit(self: *Platform) void {
        const inst = self.inst;
        _ = UnregisterHotKey(inst.hwnd, hotkey_id);
        _ = Shell_NotifyIconW(NIM_DELETE, &inst.nid);
        if (g_self == inst) g_self = null;
        _ = DestroyWindow(inst.hwnd);
        _ = DestroyMenu(inst.menu);
        if (inst.icon_on != null) _ = DestroyIcon(inst.icon_on);
        if (inst.icon_off != null) _ = DestroyIcon(inst.icon_off);
        _ = UnregisterClassW(class_name_w, inst.hinstance);
        self.gpa.destroy(inst);
    }

    pub fn run(self: *Platform) void {
        _ = self;
        var msg: MSG = undefined;
        while (GetMessageW(&msg, null, 0, 0) > 0) {
            _ = TranslateMessage(&msg);
            _ = DispatchMessageW(&msg);
        }
    }
};

fn wndProc(hwnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.c) LRESULT {
    switch (msg) {
        WM_HOTKEY => {
            if (g_self) |inst| {
                if (wParam == @as(usize, @intCast(hotkey_id))) inst.on_toggle.fire();
            }
        },
        tray_callback_msg => {
            if (g_self) |inst| {
                const event: u32 = @truncate(@as(usize, @bitCast(lParam)));
                if (event == WM_LBUTTONUP or event == WM_RBUTTONUP) {
                    _ = SetForegroundWindow(hwnd);
                    var pt: POINT = undefined;
                    _ = GetCursorPos(&pt);
                    const cmd = TrackPopupMenu(inst.menu, TPM_RIGHTBUTTON | TPM_RETURNCMD, pt.x, pt.y, 0, hwnd, null);
                    _ = PostMessageW(hwnd, WM_NULL, 0, 0);
                    if (cmd == menu_toggle_id) {
                        inst.on_toggle.fire();
                    } else if (cmd == menu_quit_id) {
                        inst.on_quit();
                        _ = DestroyWindow(hwnd);
                    } else if (cmd == menu_check_id) {
                        inst.on_check_updates();
                    } else if (cmd == menu_settings_id) {
                        inst.on_settings();
                    } else if (cmd == menu_notice_id) {
                        inst.on_open_releases();
                    }
                }
            }
        },
        apply_notice_msg => {
            if (g_self) |inst| applyNotice(inst);
        },
        WM_DESTROY => PostQuitMessage(0),
        else => return DefWindowProcW(hwnd, msg, wParam, lParam),
    }
    return 0;
}

/// Shows or hides the notice row at the top of the tray menu. Runs on the
/// message-loop thread via `apply_notice_msg`.
fn applyNotice(inst: *Instance) void {
    _ = RemoveMenu(inst.menu, @intCast(menu_notice_id), MF_BYCOMMAND);
    // The separator directly under a shown notice is always at position 0
    // once the notice item itself has been removed.
    _ = RemoveMenu(inst.menu, 0, MF_BYPOSITION);
    if (g_notice_w_len == 0) return;

    var mii = std.mem.zeroes(MENUITEMINFOW);
    mii.cbSize = @sizeOf(MENUITEMINFOW);
    mii.fMask = MIIM_ID | MIIM_STRING;
    mii.wID = @intCast(menu_notice_id);
    mii.dwTypeData = g_notice_w[0..g_notice_w_len :0].ptr;
    mii.cch = @intCast(g_notice_w_len);
    _ = InsertMenuItemW(inst.menu, 0, 1, &mii);
    _ = AppendMenuNT(inst.menu, 1);
}

/// Inserts a separator at `position`; AppendMenuW cannot target positions.
fn AppendMenuNT(menu: HMENU, position: UINT) BOOL {
    var sep = std.mem.zeroes(MENUITEMINFOW);
    sep.cbSize = @sizeOf(MENUITEMINFOW);
    sep.fMask = 0x10; // MIIM_TYPE
    sep.fType = MF_SEPARATOR;
    return InsertMenuItemW(menu, position, 1, &sep);
}

/// Stages the notice text (any thread) and pokes the message loop.
fn noticeSetImpl(ctx: *anyopaque, text: ?[]const u8) void {
    const inst: *Instance = @ptrCast(@alignCast(ctx));
    if (text) |t| {
        g_notice_w_len = utf8ToUtf16Buf(&g_notice_w, t);
    } else {
        g_notice_w_len = 0;
    }
    _ = PostMessageW(inst.hwnd, apply_notice_msg, 0, 0);
}

/// Creates (once) and shows the settings window. Called on the
/// message-loop thread from the tray menu handler.
pub fn showSettings() void {
    const inst = g_self orelse return;
    windows_settings.show(inst.hinstance, inst.hwnd, &inst.settings_host);
}

/// Status line in the settings window. Safe from any thread.
pub fn setUpdateStatus(text: ?[]const u8) void {
    windows_settings.setStatus(text);
}

/// Opens the releases page in the default browser.
pub fn openReleasesPage(io: std.Io) void {
    _ = io;
    var url_w: [256]u16 = undefined;
    const updater = @import("../core/updater.zig");
    var url_buf: [256]u8 = undefined;
    const url = std.fmt.bufPrint(&url_buf, "{s}", .{updater.releases_page_url}) catch return;
    const n = utf8ToUtf16Buf(&url_w, url);
    _ = ShellExecuteW(null, open_verb_w.ptr, url_w[0..n :0].ptr, null, null, 5); // SW_SHOWNORMAL
}

fn getPosImpl(ctx: *anyopaque) types.Point {
    _ = ctx;
    var pt: POINT = undefined;
    if (GetCursorPos(&pt) == 0) return .{ .x = 0, .y = 0 };
    return .{ .x = pt.x, .y = pt.y };
}

fn moveToImpl(ctx: *anyopaque, target: types.Point) void {
    _ = ctx;
    _ = SetCursorPos(target.x, target.y);
}

fn setEnabledImpl(ctx: *anyopaque, enabled: bool) void {
    const inst: *Instance = @ptrCast(@alignCast(ctx));
    if (inst.enabled == enabled) return;
    inst.enabled = enabled;
    inst.nid.hIcon = if (enabled) inst.icon_on else inst.icon_off;
    copyTip(inst.nid.szTip[0..], if (enabled) tip_enabled_w else tip_disabled_w);
    _ = Shell_NotifyIconW(NIM_MODIFY, &inst.nid);
}

fn copyTip(dest: []u16, src: []const u16) void {
    const n = @min(src.len, dest.len - 1);
    @memcpy(dest[0..n], src[0..n]);
    dest[n] = 0;
}
