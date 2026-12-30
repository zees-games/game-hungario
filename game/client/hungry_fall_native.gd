extends RefCounted

## gs-sim's [code]GSSimHungerCanvas[/code] for the falls and the field, which are drawn and stepped by it and by
## nothing else. Null without the library, which has been reported once.
static var canvas: Object = GSNativeHooks.make(&"GSSimHungerCanvas", "the field and the falls are not drawn")
