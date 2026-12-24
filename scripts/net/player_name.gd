class_name PlayerName
## The name others see online. Nobody has one until it is entered: until then
## (or for good) the player is an anonymous one with a number. No autoloads:
## tested headless.


static func shown(chosen: String, guest_number: int) -> String:
	return chosen if chosen != "" else "PLAYER %04d" % guest_number


## Up to 0.6 the game took the Windows user name by itself: a stored name
## that is just this one was never chosen.
static func was_chosen(stored: String, windows_user: String) -> bool:
	return stored != "" and stored != "PLAYER" and stored != windows_user.to_upper().left(16)


## Who else is online, in words.
static func others_text(n: int) -> String:
	return Lang.t("1 OTHER PLAYER ONLINE") if n == 1 else Lang.t("%d OTHER PLAYERS ONLINE") % n
