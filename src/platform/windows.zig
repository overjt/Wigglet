const std = @import("std");
const types = @import("types.zig");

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

const tray_callback_msg: UINT = WM_APP + 1;
const hotkey_id: i32 = 1;
const menu_toggle_id: i32 = 1;
const menu_quit_id: i32 = 2;
const tray_icon_id: UINT = 1;

const NIM_ADD: DWORD = 0;
const NIM_MODIFY: DWORD = 1;
const NIM_DELETE: DWORD = 2;

const NIF_MESSAGE: UINT = 0x1;
const NIF_ICON: UINT = 0x2;
const NIF_TIP: UINT = 0x4;

const MF_STRING: UINT = 0x0;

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
const tip_enabled_w = std.unicode.utf8ToUtf16LeStringLiteral(tooltip_enabled);
const tip_disabled_w = std.unicode.utf8ToUtf16LeStringLiteral(tooltip_disabled);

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
};

pub const InitOptions = struct {
    gpa: std.mem.Allocator,
    on_toggle: types.HotkeyCallback,
    on_quit: *const fn () void,
};

pub const Platform = struct {
    gpa: std.mem.Allocator,
    mover: types.MouseMover,
    tray: types.TrayController,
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
                    }
                }
            }
        },
        WM_DESTROY => PostQuitMessage(0),
        else => return DefWindowProcW(hwnd, msg, wParam, lParam),
    }
    return 0;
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
