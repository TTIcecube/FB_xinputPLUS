# FB_xinputPLUS
Just first version for a game I'm working on.
 
Keyboard mouse and Joystick handler for games writen in freebasic.
Hot-swap and load bindings from config file.
Also has event handlers like close window and pause game when windows is not active.
Also added a fix to update legacy getjoystic hotswap.
Also works with max 16 legacy getjoystics and 4 Xinput joysticks.
Xinput is beter then legacy getjoystic for make a steamgame also has no stickdrift for me.
works with windows and linux (not tested under linux)
 
GameInput2026.bas is a example code.

Note. hot-swap is only active when game is in pause mode. in this example.

You also may need to calibrate your joystick/gamepad within windows for te legacy joysticks
 
GameInput.IsPressed(ACT_FIRE) ' this can have 4 binding mouse, keyboard and joysticks (only on of state)

GameInput.GetValue(ACT_LEFT) ' this has analog value return and keyboard and mouse or buttons also work like 0 or 1)
 
If you want Xinput to work you need to add the GameInput2026.exe to your steam by adding a non-steam game.

