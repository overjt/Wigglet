package main

import (
	"math/rand"
	"runtime"
	"sync"
	"sync/atomic"
	"time"

	"github.com/getlantern/systray"
	"github.com/go-vgo/robotgo"
	"github.com/overjt/goaway/icon"
	hook "github.com/robotn/gohook"
)

var (
	enabled   int32 // Using atomic operations instead of direct bool
	closeOnce sync.Once
	stopCh    = make(chan struct{})
)

func main() {
	systray.Run(onReady, onExit)
}

func add() {
	var shortcuts []string
	if runtime.GOOS == "darwin" {
		shortcuts = []string{"cmd", "shift", "j"}
	} else {
		shortcuts = []string{"alt", "shift", "j"}
	}
	hook.Register(hook.KeyDown, shortcuts, func(e hook.Event) {
		toggleEnabled()
	})

	s := hook.Start()
	evChan := hook.Process(s)
	
	// Block and process events until stopped.
	// Process() internally runs a goroutine that continuously processes
	// keyboard events and calls registered callbacks. The returned channel
	// only signals when processing is complete (after hook.End() is called).
	select {
	case <-stopCh:
		hook.End()
	case <-evChan:
		// Process completed
	}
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
