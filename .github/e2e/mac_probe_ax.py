import ctypes
import time
from collections import deque
from ctypes import POINTER, byref, c_bool, c_char_p, c_double, c_float, c_int32, c_long, c_uint32, c_ulong, c_void_p

CF = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
AX = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")

UTF8 = 0x08000100

CF.CFStringCreateWithCString.restype = c_void_p
CF.CFStringCreateWithCString.argtypes = [c_void_p, c_char_p, c_uint32]
CF.CFStringGetLength.restype = c_long
CF.CFStringGetLength.argtypes = [c_void_p]
CF.CFStringGetMaximumSizeForEncoding.restype = c_long
CF.CFStringGetMaximumSizeForEncoding.argtypes = [c_long, c_uint32]
CF.CFStringGetCString.restype = c_bool
CF.CFStringGetCString.argtypes = [c_void_p, c_char_p, c_long, c_uint32]
CF.CFGetTypeID.restype = c_ulong
CF.CFGetTypeID.argtypes = [c_void_p]
for name in ("CFStringGetTypeID", "CFArrayGetTypeID", "CFBooleanGetTypeID", "CFNumberGetTypeID", "CFAttributedStringGetTypeID"):
    getattr(CF, name).restype = c_ulong
    getattr(CF, name).argtypes = []
CF.CFArrayGetCount.restype = c_long
CF.CFArrayGetCount.argtypes = [c_void_p]
CF.CFArrayGetValueAtIndex.restype = c_void_p
CF.CFArrayGetValueAtIndex.argtypes = [c_void_p, c_long]
CF.CFArrayCreate.restype = c_void_p
CF.CFArrayCreate.argtypes = [c_void_p, POINTER(c_void_p), c_long, c_void_p]
CF.CFBooleanGetValue.restype = c_bool
CF.CFBooleanGetValue.argtypes = [c_void_p]
CF.CFNumberGetValue.restype = c_bool
CF.CFNumberGetValue.argtypes = [c_void_p, c_long, c_void_p]
CF.CFAttributedStringGetString.restype = c_void_p
CF.CFAttributedStringGetString.argtypes = [c_void_p]
CF.CFRelease.restype = None
CF.CFRelease.argtypes = [c_void_p]

AX.AXIsProcessTrusted.restype = c_bool
AX.AXIsProcessTrusted.argtypes = []
AX.AXUIElementCreateApplication.restype = c_void_p
AX.AXUIElementCreateApplication.argtypes = [c_int32]
AX.AXUIElementCreateSystemWide.restype = c_void_p
AX.AXUIElementCreateSystemWide.argtypes = []
AX.AXUIElementCopyAttributeValue.restype = c_int32
AX.AXUIElementCopyAttributeValue.argtypes = [c_void_p, c_void_p, POINTER(c_void_p)]
AX.AXUIElementCopyMultipleAttributeValues.restype = c_int32
AX.AXUIElementCopyMultipleAttributeValues.argtypes = [c_void_p, c_void_p, c_uint32, POINTER(c_void_p)]
AX.AXUIElementSetAttributeValue.restype = c_int32
AX.AXUIElementSetAttributeValue.argtypes = [c_void_p, c_void_p, c_void_p]
AX.AXUIElementSetMessagingTimeout.restype = c_int32
AX.AXUIElementSetMessagingTimeout.argtypes = [c_void_p, c_float]
AX.AXUIElementPerformAction.restype = c_int32
AX.AXUIElementPerformAction.argtypes = [c_void_p, c_void_p]
AX.AXUIElementCopyElementAtPosition.restype = c_int32
AX.AXUIElementCopyElementAtPosition.argtypes = [c_void_p, c_float, c_float, POINTER(c_void_p)]
AX.AXUIElementGetTypeID.restype = c_ulong
AX.AXUIElementGetTypeID.argtypes = []
AX.AXValueGetTypeID.restype = c_ulong
AX.AXValueGetTypeID.argtypes = []
AX.AXValueGetType.restype = c_int32
AX.AXValueGetType.argtypes = [c_void_p]
AX.AXValueGetValue.restype = c_bool
AX.AXValueGetValue.argtypes = [c_void_p, c_int32, c_void_p]

STRING = CF.CFStringGetTypeID()
ARRAY = CF.CFArrayGetTypeID()
BOOLEAN = CF.CFBooleanGetTypeID()
NUMBER = CF.CFNumberGetTypeID()
ATTRIBUTED = CF.CFAttributedStringGetTypeID()
ELEMENT = AX.AXUIElementGetTypeID()
VALUE = AX.AXValueGetTypeID()
TRUE = c_void_p.in_dll(CF, "kCFBooleanTrue").value
ARRAY_CALLBACKS = ctypes.addressof(ctypes.c_byte.in_dll(CF, "kCFTypeArrayCallBacks"))

_strings = {}


def cfstr(text):
    if text not in _strings:
        _strings[text] = CF.CFStringCreateWithCString(None, text.encode("utf-8"), UTF8)
    return _strings[text]


def pystr(ref):
    length = CF.CFStringGetLength(ref)
    size = CF.CFStringGetMaximumSizeForEncoding(length, UTF8) + 1
    buffer = ctypes.create_string_buffer(size)
    if CF.CFStringGetCString(ref, buffer, size, UTF8):
        return buffer.value.decode("utf-8", "replace")
    return None


def convert(ref):
    if not ref:
        return None
    kind = CF.CFGetTypeID(ref)
    if kind == STRING:
        return pystr(ref)
    if kind == ATTRIBUTED:
        return pystr(CF.CFAttributedStringGetString(ref))
    if kind == BOOLEAN:
        return bool(CF.CFBooleanGetValue(ref))
    if kind == NUMBER:
        number = c_double()
        CF.CFNumberGetValue(ref, 13, byref(number))
        return number.value
    if kind == ELEMENT:
        return Handle(ref)
    if kind == ARRAY:
        return [convert(CF.CFArrayGetValueAtIndex(ref, index)) for index in range(CF.CFArrayGetCount(ref))]
    if kind == VALUE:
        value_type = AX.AXValueGetType(ref)
        if value_type in (1, 2):
            pair = (c_double * 2)()
            AX.AXValueGetValue(ref, value_type, pair)
            return (pair[0], pair[1])
        if value_type == 3:
            rect = (c_double * 4)()
            AX.AXValueGetValue(ref, value_type, rect)
            return tuple(rect)
        return None
    return None


class Handle:
    def __init__(self, ref):
        self.ref = ref


ATTRIBUTES = ["AXRole", "AXSubrole", "AXIdentifier", "AXDescription", "AXTitle", "AXValue", "AXHelp", "AXPlaceholderValue", "AXPosition", "AXSize", "AXChildren"]
_attribute_array = None


def attribute_array():
    global _attribute_array
    if _attribute_array is None:
        refs = (c_void_p * len(ATTRIBUTES))(*[cfstr(name) for name in ATTRIBUTES])
        _attribute_array = CF.CFArrayCreate(None, refs, len(ATTRIBUTES), ARRAY_CALLBACKS)
    return _attribute_array


def trusted():
    return bool(AX.AXIsProcessTrusted())


def copy(ref, attribute):
    out = c_void_p()
    error = AX.AXUIElementCopyAttributeValue(ref, cfstr(attribute), byref(out))
    if error != 0:
        return None, error
    return convert(out.value), 0


class Element:
    __slots__ = ("role", "subrole", "identifier", "description", "title", "value", "help", "placeholder", "x", "y", "w", "h", "parent", "depth", "handle", "index")

    def text(self):
        parts = [self.value, self.description, self.title]
        return " ".join(part for part in parts if isinstance(part, str) and part)

    def frame(self):
        return {"x": round(self.x, 1), "y": round(self.y, 1), "w": round(self.w, 1), "h": round(self.h, 1)}

    def center(self):
        return (self.x + self.w / 2, self.y + self.h / 2)

    def describe(self):
        bits = [self.role or "?"]
        if self.identifier:
            bits.append(f"id={self.identifier}")
        for label, item in (("desc", self.description), ("title", self.title), ("value", self.value), ("help", self.help)):
            if isinstance(item, str) and item:
                bits.append(f"{label}={item[:60]!r}")
        bits.append(f"@{round(self.x)},{round(self.y)} {round(self.w)}x{round(self.h)}")
        return " ".join(bits)


class App:
    def __init__(self, pid):
        self.pid = pid
        self.ref = AX.AXUIElementCreateApplication(pid)
        AX.AXUIElementSetMessagingTimeout(self.ref, c_float(4.0))
        self.last_error = 0

    def windows(self):
        value, error = copy(self.ref, "AXWindows")
        self.last_error = error
        return [item for item in (value or []) if isinstance(item, Handle)]

    def activate(self):
        return AX.AXUIElementSetAttributeValue(self.ref, cfstr("AXFrontmost"), c_void_p(TRUE))

    def press(self, element):
        return AX.AXUIElementPerformAction(element.handle.ref, cfstr("AXPress"))

    def snapshot(self, limit=6000):
        started = time.monotonic()
        elements = []
        windows = self.windows()
        if not windows:
            return Snapshot([], time.monotonic() - started, self.last_error)
        queue = deque([(windows[0], None, 0)])
        while queue and len(elements) < limit:
            handle, parent, depth = queue.popleft()
            out = c_void_p()
            error = AX.AXUIElementCopyMultipleAttributeValues(handle.ref, attribute_array(), 0, byref(out))
            if error != 0 or not out.value:
                continue
            values = convert(out.value) or []
            values += [None] * (len(ATTRIBUTES) - len(values))
            element = Element()
            element.role, element.subrole, element.identifier, element.description, element.title, element.value, element.help, element.placeholder = [
                item if isinstance(item, (str, bool, float)) else None for item in values[:8]]
            position = values[8] if isinstance(values[8], tuple) else (0.0, 0.0)
            size = values[9] if isinstance(values[9], tuple) else (0.0, 0.0)
            element.x, element.y = position
            element.w, element.h = size
            element.parent = parent
            element.depth = depth
            element.handle = handle
            element.index = len(elements)
            elements.append(element)
            for child in values[10] or []:
                if isinstance(child, Handle):
                    queue.append((child, element.index, depth + 1))
        return Snapshot(elements, time.monotonic() - started, 0)


class Snapshot:
    def __init__(self, elements, seconds, error):
        self.elements = elements
        self.seconds = seconds
        self.error = error

    def __len__(self):
        return len(self.elements)

    @property
    def window(self):
        return self.elements[0] if self.elements else None

    def ancestors(self, element):
        while element.parent is not None:
            element = self.elements[element.parent]
            yield element

    def find(self, predicate):
        return [element for element in self.elements if predicate(element)]

    def by_identifier(self, identifier):
        return self.find(lambda element: element.identifier == identifier)

    def with_text(self, prefix):
        return self.find(lambda element: any(isinstance(item, str) and item.startswith(prefix) for item in (element.value, element.description, element.title)))

    def roles(self):
        counts = {}
        for element in self.elements:
            counts[element.role] = counts.get(element.role, 0) + 1
        return counts

    def dump(self, path):
        with open(path, "w") as handle:
            for element in self.elements:
                handle.write("  " * element.depth + element.describe() + "\n")
