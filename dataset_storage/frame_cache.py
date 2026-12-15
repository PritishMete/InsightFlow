"""Bounded process cache of immutable versions, accessed after authorization."""
from collections import OrderedDict
from threading import RLock
from time import monotonic


class FrameCache:
    def __init__(self, max_bytes=64 * 1024 * 1024, ttl=120):
        self.max_bytes = max_bytes
        self.ttl = ttl
        self.entries = OrderedDict()
        self.lock = RLock()

    def get(self, key):
        with self.lock:
            item = self.entries.pop(key, None)
            if item is None or monotonic() - item[0] >= self.ttl:
                return None
            self.entries[key] = item
            return item[2].copy(deep=True)

    def put(self, key, frame):
        size = int(frame.memory_usage(index=True, deep=True).sum())
        if size > self.max_bytes:
            return
        with self.lock:
            now = monotonic()
            for old in list(self.entries):
                if now - self.entries[old][0] >= self.ttl or old == key:
                    del self.entries[old]
            while self.entries and sum(v[1] for v in self.entries.values()) + size > self.max_bytes:
                self.entries.popitem(last=False)
            self.entries[key] = (now, size, frame.copy(deep=True))


frames = FrameCache()
