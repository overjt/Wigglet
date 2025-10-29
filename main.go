package main

import (
	"math/rand"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/getlantern/systray"
	"github.com/go-vgo/robotgo"
	"github.com/overjt/goaway/icon"
	hook "github.com/robotn/gohook"
)

const (
	maskShiftLeft uint16 = 1 << 0
	maskMetaLeft  uint16 = 1 << 2
	maskAltLeft   uint16 = 1 << 3

	maskShiftRight uint16 = 1 << 4
	maskMetaRight  uint16 = 1 << 6
	maskAltRight   uint16 = 1 << 7

	maskShift uint16 = maskShiftLeft | maskShiftRight
	maskAlt   uint16 = maskAltLeft | maskAltRight
	maskMeta  uint16 = maskMetaLeft | maskMetaRight
)

var (
	enabled         int32 // Using atomic operations instead of direct bool
	shortcutArmed   int32 = 1
	closeOnce       sync.Once
	stopCh          = make(chan struct{})
	shortcutKeyCode = hook.Keycode["j"]
)

func main() {
	systray.Run(onReady, onExit)
}

func add() {
	if runtime.GOOS == "darwin" {
		runtime.LockOSThread()
		defer runtime.UnlockOSThread()
	}

	events := hook.Start()
	defer hook.End()

	for {
		select {
		case <-stopCh:
			return
		case e, ok := <-events:
			if !ok {
				return
			}
			handleHookEvent(e)
		}
	}
}

func handleHookEvent(e hook.Event) {
	switch e.Kind {
	case hook.KeyDown, hook.KeyHold:
		if shortcutPressed(e) && atomic.CompareAndSwapInt32(&shortcutArmed, 1, 0) {
			toggleEnabled()
		}
	case hook.KeyUp:
		if isShortcutKey(e) {
			atomic.StoreInt32(&shortcutArmed, 1)
		}
	}
}

func shortcutPressed(e hook.Event) bool {
	if !isShortcutKey(e) {
		return false
	}

	if e.Mask&maskShift == 0 {
		return false
	}

	if runtime.GOOS == "darwin" {
		return e.Mask&maskMeta != 0
	}

	return e.Mask&maskAlt != 0
}

func isShortcutKey(e hook.Event) bool {
	if shortcutKeyCode != 0 && e.Keycode == shortcutKeyCode {
		return true
	}

	if e.Keychar == 0 {
		return false
	}

	return strings.EqualFold(string(e.Keychar), "j")
}

func toggleEnabled() {
	var newState int32
	if atomic.LoadInt32(&enabled) == 0 {
		newState = 1
	} else {
		newState = 0
	}
	atomic.StoreInt32(&enabled, newState)

	if newState == 1 {
		systray.SetIcon(icon.Dataiconon)
		systray.SetTooltip("Enabled")
	} else {
		systray.SetIcon(icon.Dataiconoff)
		systray.SetTooltip("Disabled")
	}
}

func onReady() {
	go add()

	// Modern random number generation (no need for Seed in Go 1.20+)
	// rand.Seed is deprecated, the default seed is good enough
	systray.SetTooltip("Disabled")
	//systray.SetTitle("GoAway")
	systray.SetIcon(icon.Dataiconoff)

	mQuit := systray.AddMenuItem("Quit", "Quit the whole app")
	mToggle := systray.AddMenuItem("Toggle", "Toggle the app")

	// Handle menu clicks in a single goroutine to prevent goroutine leaks
	go func() {
		for {
			select {
			case <-mQuit.ClickedCh:
				systray.Quit()
				return
			case <-mToggle.ClickedCh:
				toggleEnabled()
			case <-stopCh:
				return
			}
		}
	}()

	// Main mouse jiggling loop
	ticker := time.NewTicker(100 * time.Millisecond)
	defer ticker.Stop()

	for {
		select {
		case <-ticker.C:
			if atomic.LoadInt32(&enabled) == 1 {
				x, y := robotgo.Location()
				robotgo.Move(x+rand.Intn(10)-5, y+rand.Intn(10)-5)
			}
		case <-stopCh:
			return
		}
	}
}

func onExit() {
	// Close the stop channel to signal all goroutines to exit
	closeOnce.Do(func() {
		close(stopCh)
	})
}
