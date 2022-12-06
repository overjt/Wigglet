package main

import (
	"fmt"
	"math/rand"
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
	fmt.Println("add")
	hook.Register(hook.KeyDown, []string{"j", "alt", "shift"}, func(e hook.Event) {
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
	systray.SetTitle("GoAway")
	systray.SetIcon(icon.Dataiconoff)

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
