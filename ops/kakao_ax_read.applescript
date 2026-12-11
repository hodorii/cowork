-- 맥 카카오톡 방 대화창의 글을 행 단위로 읽는다(읽기 전용: 입력·전송 없음). 인자: 방 이름. 호출: ssh mac osascript - <방>
-- 사용자가 방 창을 열어 둔 상태면 그대로 읽고 닫지 않는다. 없으면 메인 창(창 > 친구) → 채팅 탭(버튼 2) → 방 행 선택 + Return 으로 열어 읽은 뒤
-- 내가 연 창만 닫고 앞 앱을 되돌린다. 열면 그 방의 안 읽음 표시가 사라진다.
-- 날짜 구분선은 AX 에 글자가 없고 연속 발언은 발신자 표시가 빠진다(probe 실측 12-11) — 그대로 둔다. 행마다 "표시 글자 | 본문" 한 줄.
on flatten(someText)
	set savedDelimiters to AppleScript's text item delimiters
	repeat with separator in {linefeed, return}
		set AppleScript's text item delimiters to separator
		set pieces to text items of someText
		set AppleScript's text item delimiters to " "
		set someText to pieces as text
	end repeat
	set AppleScript's text item delimiters to savedDelimiters
	return someText
end flatten

on rowText(rowElement)
	set labelText to ""
	set bodyText to ""
	tell application "System Events"
		try
			repeat with labelValue in (get value of every static text of rowElement)
				set labelText to labelText & (labelValue as text) & " "
			end repeat
		end try
		try
			repeat with bodyValue in (get value of every text area of rowElement)
				set bodyText to bodyText & (bodyValue as text) & " "
			end repeat
		end try
	end tell
	if labelText & bodyText is "" then return ""
	return my flatten(labelText & "| " & bodyText)
end rowText

on run argv
	set roomName to item 1 of argv
	set openedRoom to false
	set openedMain to false
	set failureText to ""
	set collected to {}
	tell application "System Events"
		set previousApp to name of first application process whose frontmost is true
		tell process "KakaoTalk"
			try
				if not (exists (first window whose name contains roomName)) then
					set frontmost to true
					if not (exists window "카카오톡") then
						click menu item "친구" of menu 1 of menu bar item "창" of menu bar 1
						set openedMain to true
						repeat 10 times
							if exists window "카카오톡" then exit repeat
							delay 0.5
						end repeat
					end if
					set mainWindow to window "카카오톡"
					perform action "AXPress" of button 2 of mainWindow
					delay 1
					set roomTable to table 1 of scroll area 1 of mainWindow
					set targetRow to 0
					repeat with rowIndex from 1 to (count of rows of roomTable)
						try
							if (value of static text 1 of UI element 1 of row rowIndex of roomTable as text) is roomName then
								set targetRow to rowIndex
								exit repeat
							end if
						end try
					end repeat
					if targetRow is 0 then error "방 행을 못 찾음: " & roomName
					set selected of row targetRow of roomTable to true
					set frontmost to true
					delay 0.3
					key code 36
					set openedRoom to true
					repeat 10 times
						if exists (first window whose name contains roomName) then exit repeat
						delay 0.5
					end repeat
				end if
				set chatWindow to first window whose name contains roomName
				set chatTable to table 1 of scroll area 1 of chatWindow
				repeat with rowIndex from 1 to (count of rows of chatTable)
					try
						set lineText to my rowText(UI element 1 of row rowIndex of chatTable)
						if lineText is not "" then set end of collected to lineText
					end try
				end repeat
			on error errorMessage
				set failureText to errorMessage
			end try
			try
				if openedRoom then click (first button of (first window whose name contains roomName) whose subrole is "AXCloseButton")
			end try
			try
				if openedMain then click (first button of window "카카오톡" whose subrole is "AXCloseButton")
			end try
		end tell
		try
			set frontmost of process previousApp to true
		end try
	end tell
	if failureText is not "" then error failureText
	set AppleScript's text item delimiters to linefeed
	return collected as text
end run
