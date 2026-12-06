on findElement(appProcess, label)
	set fallback to missing value
	set seen to ""
	tell application "System Events"
		set everything to entire contents of window 1 of appProcess
		repeat with candidate in everything
			try
				set itemRole to role of candidate
				set itemText to ""
				try
					set itemText to itemText & " d=" & (description of candidate)
				end try
				try
					set itemText to itemText & " n=" & (name of candidate)
				end try
				try
					set itemText to itemText & " h=" & (help of candidate)
				end try
				set seen to seen & itemRole & ", "
				if itemText contains label or itemText contains "Opus" then
					log itemRole & itemText
					if itemRole is in {"AXMenuButton", "AXPopUpButton"} then return candidate
					if fallback is missing value then set fallback to candidate
				end if
			end try
		end repeat
	end tell
	if fallback is not missing value then return fallback
	error "No element labelled " & label & " among " & seen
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
		try
			set picker to my findElement(appProcess, item 3 of argv)
			ignoring application responses
				tell application "System Events" to perform action "AXShowMenu" of picker
			end ignoring
		on error message
			log message
			tell application "System Events"
				set {windowX, windowY} to position of window 1 of appProcess
				set {windowWidth, windowHeight} to size of window 1 of appProcess
				log "click at " & (windowX + windowWidth - 209) & "," & (windowY + windowHeight - 34)
				ignoring application responses
					click appProcess at {windowX + windowWidth - 209, windowY + windowHeight - 34}
				end ignoring
			end tell
		end try
		delay 2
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
