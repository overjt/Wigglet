package main

import (
	"math/rand"
	"runtime"
	"time"

	"github.com/getlantern/systray"
	"github.com/go-vgo/robotgo"
	"github.com/overjt/goaway/icon"
	hook "github.com/robotn/gohook"
)

var enabled = false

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
		enabled = !enabled

		if enabled {
			systray.SetIcon(icon.Dataiconon)
			systray.SetTooltip("Enabled")
		} else {
			systray.SetIcon(icon.Dataiconoff)
			systray.SetTooltip("Disabled")
		}
	})

	s := hook.Start()
	<-hook.Process(s)
}

func onReady() {
	go add()

	rand.Seed(time.Now().UnixNano())
	systray.SetTooltip("Disabled")
	//systray.SetTitle("GoAway")
	systray.SetIcon(icon.Dataiconoff)
	mQuit := systray.AddMenuItem("Quit", "Quit the whole app")
	go func() {
		<-mQuit.ClickedCh
		systray.Quit()
	}()

	mToggle := systray.AddMenuItem("Toggle", "Toggle the app")
	go func() {
		<-mToggle.ClickedCh
		enabled = !enabled

		if enabled {
			systray.SetIcon(icon.Dataiconon)
			systray.SetTooltip("Enabled")
		} else {
			systray.SetIcon(icon.Dataiconoff)
			systray.SetTooltip("Disabled")
		}
	}()

	for {
		if enabled {
			x, y := robotgo.Location()
			robotgo.Move(x+rand.Intn(10)-5, y+rand.Intn(10)-5)
		}
		robotgo.MilliSleep(100)
	}
}

func onExit() {
}
