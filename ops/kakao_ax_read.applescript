-- 맥 카카오톡 방 대화창의 글을 줄 단위로 읽는다(읽기 전용: 입력·전송 없음). 인자: 방 이름. 호출: ssh mac osascript - <방>
-- 앞 앱을 기억하고, 방 창이 이미 있으면 그대로 읽고(사용자 창은 닫지 않음), 없으면 메인 창 → 채팅 탭 → 방 행으로 열어 읽은 뒤 연 창만 닫는다.
-- 실제 맥 시험 전 초안: 채팅 탭·방 행의 AX 이름은 맥 유휴 때 실측해 고친다.
on run argv
	set roomName to item 1 of argv
	set openedByScript to false
	tell application "System Events"
		set previousApp to name of first application process whose frontmost is true
		tell process "KakaoTalk"
			if not (exists (first window whose name contains roomName)) then
				click menu item "친구" of menu 1 of menu bar item "창" of menu bar 1
				delay 0.6
				set mainWindow to window "카카오톡"
				click (first radio button of mainWindow whose description contains "채팅")
				delay 0.4
				set roomRow to first row of (first table of (first scroll area of mainWindow)) whose (value of static text 1 of UI element 1) contains roomName
				perform action "AXPress" of roomRow
				delay 0.8
				set openedByScript to true
			end if
			set chatWindow to first window whose name contains roomName
			set collected to {}
			repeat with textItem in (every static text of (entire contents of chatWindow))
				try
					set end of collected to (value of textItem as text)
				end try
			end repeat
			if openedByScript then click (first button of chatWindow whose subrole is "AXCloseButton")
		end tell
		try
			set frontmost of process previousApp to true
		end try
	end tell
	set AppleScript's text item delimiters to linefeed
	return collected as text
end run
