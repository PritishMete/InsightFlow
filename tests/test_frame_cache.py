import pandas as pd

from dataset_storage.frame_cache import FrameCache


def test_mutation_and_scope_isolation():
    cache = FrameCache()
    source = pd.DataFrame({'amount': [7]})
    key = ('org', 'workspace', 'dataset', 'v1')
    cache.put(key, source)
    source.iloc[0, 0] = 999
    copy = cache.get(key)
    assert copy.iloc[0, 0] == 7
    copy.iloc[0, 0] = 888
    assert cache.get(key).iloc[0, 0] == 7
    for other in [('other', *key[1:]), (*key[:3], 'v2')]:
        assert cache.get(other) is None


def test_expiry_and_memory_limit(monkeypatch):
    import dataset_storage.frame_cache as module
    now = [1]
    monkeypatch.setattr(module, 'monotonic', lambda: now[0])
    frame = pd.DataFrame({'amount': [7]})
    size = int(frame.memory_usage(index=True, deep=True).sum())
    cache = FrameCache(max_bytes=size, ttl=5)
    cache.put('a', frame)
    cache.put('b', frame)
    assert cache.get('a') is None
    assert cache.get('b') is not None
    now[0] = 7
    assert cache.get('b') is None
    cache.put('huge', pd.concat([frame] * 100))
    assert cache.get('huge') is None
