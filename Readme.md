# Virtual Extended Keyboard Mouse

Virtual Extended Keyboard Mouse allows you to type numpad using Mac keyboard without numpad. It also allows you to type f1-f12 on Macbook with touch bar. It also allows you to click, move the mouse, and save clicks using keyboard.

Virtual Extended Keyboard Mouse is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY, expressed or implied, of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. Please see the [GNU General Public License](http://www.gnu.org/licenses/) for more details.

## Download
Here is the direct link to download [Virtual Extended Keyboard Mouse v1.0.0-beta.2.](https://github.com/chigkim/Virtual-Extended-Keyboard/releases/download/v1.0.0-beta.2/Virtual-Extended-Keyboard-Mouse_v1.0.0-beta.2.zip)

## Installation
* It requires macOS 12 or later.
* Copy the Virtual Extended Keyboard Mouse.app to your Applications folder.
* First time when you run, it'll display a system alert asking you to allow accessibility permission in System Settings.
* Grant the accessibility permission in System Settings.
* The first time the app speaks, macOS asks whether it can control VoiceOver. Allow it, so the app can speak through VoiceOver.
* Make sure you can find the app in menu extra by pressing vo+m twice
* Open up a text editor and press fn+1, fn+2, fn+3, and it should type 1 2 3. On Macbook with touch bar, press fn+j, fn+k, fn+l instead.

## Menu Extra
* Enable Keyboard: Turns the numpad and function key mapping on and off. It's on by default.
* Enable Mouse: Turns the mouse commands on and off. It's off by default.
* Launch on Login: Runs the app when you log in.
* Manage Clicks…: Opens a window where you can edit, delete, export, and import saved clicks. Select Last Performed selects the saved click you performed last. Search, or command+f, shows only clicks whose name contains what you type. Down arrow or return moves to the list.
* Permissions: Shows whether the app has accessibility permission and permission to control VoiceOver. You can also reset all permissions here.
* Updates: Check for updates, choose whether to check for and install updates automatically, and choose whether to download beta releases.
* Quit

## Mapping
The app picks the mapping automatically depending on whether your Mac has touch bar.

### Mac without touch bar
* Num 1-0: fn 1-0

### Macbook with touch bar
* Num 1 2 3: fn j k l
* Num 4 5 6: fn u i o
* Num 7 8 9: fn 7 8 9
* Num 0: fn m
* Escape: fn `
* f1 f2 f3 f4: fn 1 2 3 4
* f5 f6 f7 f8: fn q w e r
* f9 f10 f11 f12: fn a s d f
* f16 f17 f18 f19: fn z x c v

### Both
* Num -: fn -
* Num +: fn =
* Num .: fn .
* Num *: fn ,
* Num /: fn /
* Num =: fn ;
* Num clear: fn '
* Num enter: fn return

## Mouse Commands
Press control+escape or choose Enable Mouse in menu extra to turn on mouse commands. The other commands work only while they're on.

* Modifiers+\`: Click at the mouse pointer while holding the modifiers. For example, shift+\` does shift-click, and command+option+\` does command+option-click. It works with any combination of command, option, control, and shift. While mouse commands are on, shift+\` doesn't type ~.
* Command+option+shift+arrows: Move the mouse pointer 10 points.
* Command+option+shift+m: Show the mouse menu.
* Command+option+shift+c: Show the saved clicks menu.

### Mouse Menu
* Copy Screen Coordinates: Copy the mouse position from the top left of the screen.
* Copy Window Coordinates: Copy the mouse position from the top left of the front window.
* Move to Window Center
* Move to Coordinates…: Type coordinates such as 50,60. They're in the front window unless you check Use screen coordinates.
* Move to Clipboard Window Coordinates: Move to the coordinates in the clipboard, in the front window.
* Move to Clipboard Screen Coordinates: Move to the coordinates in the clipboard, on the screen.
* Zoom Window: Make the front window fill the screen, except the menu bar and Dock.

## Saved Clicks

* Put the mouse pointer where you want to click, press command+option+shift+c, and choose New Click…. The application, window, and coordinates are filled in from the front window and the mouse pointer. Give it a name and press Save.
* If you leave application or window empty, the click works in any application or any window.
* Application and window match if their names contain what you typed, ignoring case.
* Window contains text tells apart windows with the same name. It matches text the window shows to VoiceOver, such as labels, buttons, and values.
* Coordinates are from the top left of the window. Check Use screen coordinates to use the top left of the screen instead.
* In New Click, checking or unchecking Use screen coordinates fills in the coordinates for the same spot.
* Check command, option, control, or shift to click while holding those modifiers.
* Press command+option+shift+c to show the saved clicks menu.
* The app won't click if the front application or window doesn't match the saved click.
* After you perform a saved click, the menu also shows Relocate (name) to Pointer…. It moves that saved click to where the mouse pointer is.

### Shortcuts
* In New Click or Manage Clicks, choose Record Shortcut and press the keys. Escape cancels. Clear Shortcut removes the shortcut.
* A shortcut needs command, option, or control, unless it's a function key such as f6.
* A shortcut runs the saved click only when the front application and window match. Otherwise the keys go to the application as usual.
* Shortcuts work only while mouse commands are on.
* VoiceOver speaks the name of the click when it runs.
* Several saved clicks can share a shortcut, for example one per application. If more than one matches, a click for the front window runs first, then a click for any window of the application, then a click that works anywhere.
* The saved clicks menu shows the shortcut next to the click that it would run.
