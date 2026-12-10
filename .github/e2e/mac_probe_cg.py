import ctypes
import time
from ctypes import POINTER, c_bool, c_double, c_int32, c_int64, c_uint16, c_uint32, c_uint64, c_ulong, c_void_p

CG = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
CF = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")


class CGPoint(ctypes.Structure):
    _fields_ = [("x", c_double), ("y", c_double)]


class CGSize(ctypes.Structure):
    _fields_ = [("width", c_double), ("height", c_double)]


class CGRect(ctypes.Structure):
    _fields_ = [("origin", CGPoint), ("size", CGSize)]


CG.CGEventCreate.restype = c_void_p
CG.CGEventCreate.argtypes = [c_void_p]
CG.CGEventGetLocation.restype = CGPoint
CG.CGEventGetLocation.argtypes = [c_void_p]
CG.CGEventCreateMouseEvent.restype = c_void_p
CG.CGEventCreateMouseEvent.argtypes = [c_void_p, c_uint32, CGPoint, c_uint32]
CG.CGEventCreateScrollWheelEvent2.restype = c_void_p
CG.CGEventCreateScrollWheelEvent2.argtypes = [c_void_p, c_uint32, c_uint32, c_int32, c_int32, c_int32]
CG.CGEventCreateKeyboardEvent.restype = c_void_p
CG.CGEventCreateKeyboardEvent.argtypes = [c_void_p, c_uint16, c_bool]
CG.CGEventKeyboardSetUnicodeString.restype = None
CG.CGEventKeyboardSetUnicodeString.argtypes = [c_void_p, c_ulong, POINTER(c_uint16)]
CG.CGEventSetIntegerValueField.restype = None
CG.CGEventSetIntegerValueField.argtypes = [c_void_p, c_uint32, c_int64]
CG.CGEventGetIntegerValueField.restype = c_int64
CG.CGEventGetIntegerValueField.argtypes = [c_void_p, c_uint32]
CG.CGEventSetDoubleValueField.restype = None
CG.CGEventSetDoubleValueField.argtypes = [c_void_p, c_uint32, c_double]
CG.CGEventSetLocation.restype = None
CG.CGEventSetLocation.argtypes = [c_void_p, CGPoint]
CG.CGEventSetFlags.restype = None
CG.CGEventSetFlags.argtypes = [c_void_p, c_uint64]
CG.CGEventPost.restype = None
CG.CGEventPost.argtypes = [c_uint32, c_void_p]
CG.CGMainDisplayID.restype = c_uint32
CG.CGMainDisplayID.argtypes = []
CG.CGDisplayBounds.restype = CGRect
CG.CGDisplayBounds.argtypes = [c_uint32]
CG.CGDisplayPixelsWide.restype = c_ulong
CG.CGDisplayPixelsWide.argtypes = [c_uint32]
CG.CGDisplayPixelsHigh.restype = c_ulong
CG.CGDisplayPixelsHigh.argtypes = [c_uint32]
CF.CFRelease.restype = None
CF.CFRelease.argtypes = [c_void_p]
CF.CFDataGetLength.restype = ctypes.c_long
CF.CFDataGetLength.argtypes = [c_void_p]
CF.CFDataGetBytePtr.restype = c_void_p
CF.CFDataGetBytePtr.argtypes = [c_void_p]
for _name in ("CGImageGetWidth", "CGImageGetHeight", "CGImageGetBytesPerRow", "CGImageGetBitsPerPixel"):
    getattr(CG, _name).restype = c_ulong
    getattr(CG, _name).argtypes = [c_void_p]
CG.CGImageGetDataProvider.restype = c_void_p
CG.CGImageGetDataProvider.argtypes = [c_void_p]
CG.CGDataProviderCopyData.restype = c_void_p
CG.CGDataProviderCopyData.argtypes = [c_void_p]
try:
    CG.CGWindowListCreateImage.restype = c_void_p
    CG.CGWindowListCreateImage.argtypes = [CGRect, c_uint32, c_uint32, c_uint32]
    GRAB = True
except AttributeError:
    GRAB = False

HID = 0
MOUSE_MOVED = 5
LEFT_DOWN = 1
LEFT_UP = 2
KEY_RETURN = 36

CLICK_STATE = 1
SCROLL_DELTA_1 = 11
SCROLL_POINT_DELTA_1 = 96
SCROLL_FIXED_DELTA_1 = 93
SCROLL_CONTINUOUS = 88
SCROLL_PHASE = 99
SCROLL_MOMENTUM_PHASE = 123

PHASE_BEGAN = 1
PHASE_CHANGED = 2
PHASE_ENDED = 4
PHASE_MAY_BEGIN = 128
MOMENTUM_BEGIN = 1
MOMENTUM_CONTINUE = 2
MOMENTUM_END = 3

UNIT_PIXEL = 0
UNIT_LINE = 1

FRAME = 1 / 60


def preflight():
    result = {}
    for name in ("CGPreflightPostEventAccess", "CGPreflightListenEventAccess", "CGPreflightScreenCaptureAccess"):
        try:
            function = getattr(CG, name)
            function.restype = c_bool
            function.argtypes = []
            result[name] = bool(function())
        except AttributeError:
            result[name] = None
    return result


def display():
    main = CG.CGMainDisplayID()
    bounds = CG.CGDisplayBounds(main)
    return {"points": [bounds.size.width, bounds.size.height], "pixels": [CG.CGDisplayPixelsWide(main), CG.CGDisplayPixelsHigh(main)]}


def cursor():
    event = CG.CGEventCreate(None)
    point = CG.CGEventGetLocation(event)
    CF.CFRelease(event)
    return (point.x, point.y)


def post(event):
    CG.CGEventPost(HID, event)
    CF.CFRelease(event)


def move(x, y):
    post(CG.CGEventCreateMouseEvent(None, MOUSE_MOVED, CGPoint(x, y), 0))


def move_checked(x, y, settle=0.15):
    move(x, y)
    time.sleep(settle)
    at = cursor()
    return abs(at[0] - x) <= 1.5 and abs(at[1] - y) <= 1.5, at


def click(x, y):
    moved, at = move_checked(x, y, 0.12)
    for kind in (LEFT_DOWN, LEFT_UP):
        event = CG.CGEventCreateMouseEvent(None, kind, CGPoint(x, y), 0)
        CG.CGEventSetIntegerValueField(event, CLICK_STATE, 1)
        post(event)
        time.sleep(0.06)
    return moved, at


def _scroll_event(x, y, units, delta, phase=0, momentum=0, continuous=None):
    event = CG.CGEventCreateScrollWheelEvent2(None, units, 1, int(delta), 0, 0)
    CG.CGEventSetLocation(event, CGPoint(x, y))
    if continuous is not None:
        CG.CGEventSetIntegerValueField(event, SCROLL_CONTINUOUS, 1 if continuous else 0)
    if phase:
        CG.CGEventSetIntegerValueField(event, SCROLL_PHASE, phase)
    if momentum:
        CG.CGEventSetIntegerValueField(event, SCROLL_MOMENTUM_PHASE, momentum)
    post(event)


def phased_scroll(x, y, distance, step=40, momentum=True, frame=FRAME):
    sign = 1 if distance >= 0 else -1
    total = abs(int(distance))
    tail = []
    if momentum:
        value = step * 0.9
        while value >= 3 and sum(tail) + value <= total / 2:
            tail.append(int(value))
            value *= 0.88
    drag = total - sum(tail)
    events = 0
    move(x, y)
    time.sleep(0.05)
    _scroll_event(x, y, UNIT_PIXEL, 0, phase=PHASE_MAY_BEGIN, continuous=True)
    events += 1
    time.sleep(frame)
    sent = 0
    first = True
    while sent < drag:
        delta = min(step, drag - sent)
        _scroll_event(x, y, UNIT_PIXEL, sign * delta, phase=PHASE_BEGAN if first else PHASE_CHANGED, continuous=True)
        events += 1
        first = False
        sent += delta
        time.sleep(frame)
    _scroll_event(x, y, UNIT_PIXEL, 0, phase=PHASE_ENDED, continuous=True)
    events += 1
    time.sleep(frame)
    for index, delta in enumerate(tail):
        _scroll_event(x, y, UNIT_PIXEL, sign * delta, momentum=MOMENTUM_BEGIN if index == 0 else MOMENTUM_CONTINUE, continuous=True)
        events += 1
        sent += delta
        time.sleep(frame)
    if tail:
        _scroll_event(x, y, UNIT_PIXEL, 0, momentum=MOMENTUM_END, continuous=True)
        events += 1
    return sign * sent, events


def wheel(x, y, lines, interval=0.03):
    sign = 1 if lines >= 0 else -1
    move(x, y)
    time.sleep(0.05)
    for _ in range(abs(int(lines))):
        _scroll_event(x, y, UNIT_LINE, sign, continuous=False)
        time.sleep(interval)
    return lines


def key(code, flags=0):
    for down in (True, False):
        event = CG.CGEventCreateKeyboardEvent(None, code, down)
        if flags:
            CG.CGEventSetFlags(event, flags)
        post(event)
        time.sleep(0.02)


def grab(x, y, w, h):
    if not GRAB:
        return None
    image = CG.CGWindowListCreateImage(CGRect(CGPoint(x, y), CGSize(w, h)), 1, 0, 0)
    if not image:
        return None
    try:
        if CG.CGImageGetBitsPerPixel(image) != 32:
            return None
        width, height, row = CG.CGImageGetWidth(image), CG.CGImageGetHeight(image), CG.CGImageGetBytesPerRow(image)
        data = CG.CGDataProviderCopyData(CG.CGImageGetDataProvider(image))
        if not data:
            return None
        raw = ctypes.string_at(CF.CFDataGetBytePtr(data), CF.CFDataGetLength(data))
        CF.CFRelease(data)
        return width, height, row, raw
    finally:
        CF.CFRelease(image)


def type_text(text, interval=0.03):
    for character in text:
        units = character.encode("utf-16-le")
        codes = (c_uint16 * (len(units) // 2)).from_buffer_copy(units)
        for down in (True, False):
            event = CG.CGEventCreateKeyboardEvent(None, 0, down)
            CG.CGEventKeyboardSetUnicodeString(event, len(codes), codes)
            post(event)
            time.sleep(0.01)
        time.sleep(interval)
