on findElement(appProcess, label)
	tell application "System Events"
		repeat with candidate in (entire contents of window 1 of appProcess)
			try
				if (description of candidate is label) or (name of candidate is label) then return candidate
			end try
		end repeat
	end tell
	error "No element labelled " & label
end findElement

on run argv
	set mode to item 1 of argv
	set appID to (item 2 of argv) as integer
	tell application "System Events"
		set appProcess to first process whose unix id is appID
		set frontmost of appProcess to true
	end tell
	delay 0.5
	if mode is "open" then
		set picker to my findElement(appProcess, item 3 of argv)
		ignoring application responses
			tell application "System Events" to click picker
		end ignoring
		delay 0.5
		do shell script "killall 'System Events' || true"
	else
		set steps to (item 3 of argv) as integer
		tell application "System Events"
			repeat steps times
				key code 125
				delay 0.2
			end repeat
			key code 124
		end tell
	end if
end run
