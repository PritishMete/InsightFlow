from types import SimpleNamespace

import pandas as pd
import pytest


def test_plural_columns_are_redacted_without_overriding_real_columns(monkeypatch):
    import privacy_context
    monkeypatch.setattr(privacy_context, 'strict_enabled', lambda: True)
    assert privacy_context.sanitize_user_text('rank plants within priorities', ['Plant', 'Priority']) == 'rank FIELD_01 within FIELD_02'
    assert privacy_context.sanitize_user_text('Plant and Plants', ['Plant', 'Plants']) == 'FIELD_01 and FIELD_02'


def test_cached_version_still_checks_lifecycle_and_permission(monkeypatch):
    from dataset_storage import service, frame_cache

    cache = frame_cache.FrameCache()
    cache.put(('org', 'w', 'd', 'pk'), pd.DataFrame({'amount': [7]}))
    monkeypatch.setattr(frame_cache, 'frames', cache)
    version = SimpleNamespace(version_pk='pk', status='ready')
    closed = []
    repo = SimpleNamespace(
        db=SimpleNamespace(close=lambda: closed.append(True)),
        get_by_id=lambda _: SimpleNamespace(organization_id='org'),
        get_version=lambda *_: version,
    )
    monkeypatch.setattr(service, 'DatasetRepository', lambda _: repo)
    monkeypatch.setattr('core.db.SessionLocal', lambda: None)
    decision = dict(authorized=True, workspace_authorized=True, workspace_id='w',
                    working_copy_id='c', action='analysis.run', source_dataset_id='d',
                    source_version='v', organization_id='org')
    kwargs = dict(workspace_id='w', token='test', working_copy_id='c', request_decision=decision)
    assert service.load_managed_dataset_dataframe(**kwargs).iloc[0, 0] == 7
    version.status = 'deleted'
    with pytest.raises(FileNotFoundError):
        service.load_managed_dataset_dataframe(**kwargs)
    assert len(closed) == 2
    def denied(*args):
        raise PermissionError('revoked')
    monkeypatch.setattr(service, '_claims', denied)
    with pytest.raises(PermissionError):
        service.load_managed_dataset_dataframe(**(kwargs | {'request_decision': None}))


def test_complex_average_and_partition_plans_execute():
    from query_router import build_sql_from_plan, _execute_sql
    frame = pd.DataFrame({'Group': ['A', 'A', 'A', 'B', 'B', 'B'],
                          'Entity': ['X', 'Y', 'Z', 'X', 'Y', 'Z'],
                          'Cost': [2, 9, 5, 8, 3, 1], 'Delay': [1, 9, 8, 2, 7, 3]})
    plan = {'group_by': ['Group', 'Entity'],
            'metrics': [{'column': 'Cost', 'function': 'sum', 'alias': 'total'}],
            'window': {'type': 'rank', 'partition_by': ['Group'],
                       'order_by': [{'column': 'total', 'direction': 'desc'}]},
            'keep_top_n_per_partition': 2}
    result = _execute_sql(build_sql_from_plan(plan, list(frame.columns)), frame)
    assert {(r['Group'], r['Entity'], r['total'], r['rnk']) for r in result['rows']} == {
        ('A', 'Y', 9, 1), ('A', 'Z', 5, 2), ('B', 'X', 8, 1), ('B', 'Y', 3, 2)}
    plan = {'group_by': ['Group'],
            'metrics': [{'column': 'Cost', 'function': 'avg', 'alias': 'mean'}],
            'filters': [{'column': 'Delay', 'operator': 'above_average'}]}
    result = _execute_sql(build_sql_from_plan(plan, list(frame.columns)), frame)
    assert {r['Group']: r['mean'] for r in result['rows']} == {'A': 7, 'B': 3}


def test_disabled_learner_does_not_profile_dataset(monkeypatch):
    import asyncio
    import query_router
    monkeypatch.setattr(query_router, 'get_learning_bridge', lambda: SimpleNamespace(enabled=False))
    def unexpected(*args):
        raise AssertionError('disabled learner profiled data')
    monkeypatch.setattr(query_router, 'build_safe_query_abstraction', unexpected)
    debug = query_router._empty_learning_debug()
    assert asyncio.run(query_router._try_learning_plan('complex question', pd.DataFrame(), [], learning_debug=debug)) is None
    assert debug['learner_rejection_reason'] == 'unavailable'
