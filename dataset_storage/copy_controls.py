"""Narrow delegation of working-copy distribution. Never authorizes original writes."""
from __future__ import annotations

import hashlib
import json
import uuid

from sqlalchemy import text

from datasets.repository import DatasetRepository
from firebase_authz.service import AuthzError


HEAD = 'branch_head'
MANAGER = 'manager'
LEAD = 'team_lead'
STAFF = {'data_analyst', 'employee', 'analyst'}


def assigned_catalog(db, ctx, items):
    """Return only the caller's assigned handles. Profile and row reads still reauthorize."""
    if not items or not ctx.get('principal_id') or not ctx.get('workspace_id'):
        return
    roles = set(ctx.get('role_ids', []))
    if roles & {'organization_owner', 'external_viewer'}:
        return
    params = dict(org=ctx['organization_id'], ws=ctx['workspace_id'], actor=ctx['principal_id'],
                  ids=[str(i['dataset_id']) for i in items])
    handles = {}
    if not roles & {HEAD, MANAGER} and 'working_copy.view' in ctx.get('permissions', []):
        handles = dict(db.execute(text("""
            SELECT DISTINCT ON (w.source_dataset_id) w.source_dataset_id, w.working_copy_id
            FROM working_copy_authorization w JOIN working_copy_assignments a
              ON a.organization_id=w.organization_id AND a.working_copy_id=w.working_copy_id
            WHERE w.organization_id=:org AND w.source_dataset_id=ANY(:ids)
              AND a.principal_id=:actor AND a.status='active' AND w.status='active'
              AND a.assigned_by_principal_id=w.created_by_principal_id
              AND left(w.working_copy_id,6)='wc_dg_'
            ORDER BY w.source_dataset_id, w.created_at DESC
        """), params).all())
    # Reuse only the signed-in supervisor's own pristine snapshot. Never pick
    # a distributed, edited, obsolete or independently shared working copy.
    needed = {'dataset.create_working_copy', 'working_copy.view'}
    if roles in ({HEAD}, {MANAGER}) and needed.issubset(ctx.get('permissions', [])):
        snapshots = db.execute(text("""
            SELECT DISTINCT ON (w.source_dataset_id) w.source_dataset_id,
                   w.source_version, w.working_copy_id
            FROM working_copy_authorization w
            JOIN resource_grants g ON g.organization_id=w.organization_id
              AND g.resource_id=w.working_copy_id AND g.principal_id=:actor
            WHERE w.organization_id=:org AND w.source_dataset_id=ANY(:ids)
              AND w.created_by_principal_id=:actor AND w.status='active' AND w.version=1
              AND left(w.working_copy_id,6)<>'wc_dg_' AND jsonb_exists(g.permissions, 'working_copy.view')
              AND NOT EXISTS (SELECT 1 FROM working_copy_assignments a
                  WHERE a.organization_id=w.organization_id AND a.working_copy_id=w.working_copy_id)
              AND NOT EXISTS (SELECT 1 FROM resource_grants other_grant
                  WHERE other_grant.organization_id=w.organization_id
                    AND other_grant.resource_id=w.working_copy_id AND other_grant.principal_id<>:actor)
            ORDER BY w.source_dataset_id, w.created_at DESC
        """), params).all()
        private = {(str(ds), str(ver)): copy for ds, ver, copy in snapshots}
        for item in items:
            if item.get('status') == 'ready' and item.get('current_version'):
                key = (str(item['dataset_id']), str(item['current_version']))
                if key in private:
                    item['private_copy_id'] = private[key]
    scoped = set()
    if roles in ({MANAGER}, {LEAD}):
        scoped = set(db.execute(text("""
            SELECT dataset_id FROM dataset_copy_mandates
            WHERE organization_id=:org AND workspace_id=:ws AND dataset_id=ANY(:ids)
              AND delegate_id=:actor AND delegate_role=:role
        """), dict(params, role=next(iter(roles)))).scalars())
    for item in items:
        key = str(item['dataset_id'])
        if key in handles:
            item['assigned_copy_id'] = handles[key]
        if (roles == {HEAD} and 'dataset.manage_acl' in ctx.get('permissions', [])) or key in scoped:
            item['copy_controls'] = True


def _members(db, p):
    rows = db.execute(text("""
        SELECT oa.principal_id, m.employee_id, oa.role_id, oa.assignment_id,
               oa.section_id, oa.reports_to_assignment_id, oa.location_id
        FROM organizational_assignments oa
        JOIN member_roles r ON r.organization_id=oa.organization_id
          AND r.principal_id=oa.principal_id AND r.role_id=oa.role_id
        JOIN organization_members m ON m.organization_id=oa.organization_id
          AND m.principal_id=oa.principal_id AND m.workspace_id=:ws AND m.status='active'
        JOIN locations l ON l.organization_id=oa.organization_id AND l.location_id=oa.location_id
          AND l.status='active'
        WHERE oa.organization_id=:org AND oa.status='active'
          AND (oa.section_id IS NULL OR EXISTS (SELECT 1 FROM sections s
              WHERE s.organization_id=oa.organization_id AND s.location_id=oa.location_id
                AND s.section_id=oa.section_id AND s.status='active'))
          AND EXISTS (SELECT 1 FROM identity_bindings b WHERE b.principal_id=m.principal_id
                      AND b.status='active' AND b.provider='supabase')
          AND NOT EXISTS (SELECT 1 FROM member_roles r2 WHERE r2.organization_id=r.organization_id
                      AND r2.principal_id=r.principal_id AND r2.role_id<>r.role_id)
        ORDER BY oa.principal_id, oa.assignment_id FOR SHARE OF oa, r, m, l
    """), p).mappings().all()
    members = {}
    for r in rows:
        if r['location_id'] != p['loc'] or not r['employee_id']:
            continue
        person = members.setdefault(r['principal_id'], dict(role=r['role_id'], label=r['employee_id'],
                                                           sections=set(), parents=set(), assignments=set()))
        person['assignments'].add(r['assignment_id'])
        if r['section_id']:
            person['sections'].add(r['section_id'])
        if r['reports_to_assignment_id']:
            person['parents'].add(r['reports_to_assignment_id'])
    return members


def _eligible(supervisor, person):
    if supervisor['role'] not in {MANAGER, LEAD}:
        return False
    if person['role'] not in STAFF and not (supervisor['role'] == MANAGER and person['role'] == LEAD):
        return False
    if person['parents'] and not supervisor['assignments'].intersection(person['parents']):
        return False
    if person['sections'] and (supervisor['sections'] or supervisor['role'] == LEAD):
        return bool(person['sections'] & supervisor['sections'])
    return True  # Unassigned staff still require individual Branch Head approval.


def _valid(row, people, rules):
    if not row:
        return False
    delegate, recipient, issuer = row['delegate_id'], row['recipient_id'], row['issuer_id']
    if not all(k in people for k in (issuer, delegate, recipient)):
        return False
    if (people[delegate]['role'] != row['delegate_role'] or people[recipient]['role'] != row['recipient_role']
            or not _eligible(people[delegate], people[recipient])):
        return False
    if row['parent_issuer'] is None:
        return people[issuer]['role'] == HEAD
    if people[issuer]['role'] != MANAGER or row['delegate_role'] != LEAD:
        return False
    for target in (delegate, recipient):
        parent = rules.get((issuer, target))
        if not parent or parent['parent_issuer'] is not None or parent['issuer_id'] != row['parent_issuer']:
            return False
        if not _valid(parent, people, rules):
            return False
    return True


def _choices(actor, people, rules):
    """Generate the server's permitted actions, also used to validate each write."""
    role = people[actor]['role']
    def label(uid):
        return str(people[uid]['label']) + ' · ' + people[uid]['role'].replace('_', ' ')
    def option(op, who, target, active):
        return dict(kind=op, delegate=who, recipient=target, name=label(who),
                    member=label(target), active=bool(active))
    if role in {MANAGER, LEAD}:
        for (who, target), row in rules.items():
            if who == actor and _valid(row, people, rules):
                yield option('copy', who, target, row['copy_id'])
    if role not in {HEAD, MANAGER}:
        return
    for who, supervisor in people.items():
        if who == actor or supervisor['role'] not in ({LEAD, MANAGER} if role == HEAD else {LEAD}):
            continue
        for target, person in people.items():
            if target in {who, actor} or not _eligible(supervisor, person):
                continue
            existing = rules.get((who, target))
            if role == MANAGER:
                parents = [rules.get((actor, uid)) for uid in (who, target)]
                if not all(_valid(r, people, rules) for r in parents):
                    continue
                if parents[0]['issuer_id'] != parents[1]['issuer_id'] or (existing and existing['issuer_id'] != actor):
                    continue
            yield option('delegate', who, target, existing)


_SCOPE = 'organization_id=:org AND workspace_id=:ws AND dataset_id=:ds AND location_id=:loc'


def _withdraw(db, p, row):
    if not row['copy_id']:
        return
    args = dict(p, copy=row['copy_id'], target=row['recipient_id'], owner=row['delegate_id'])
    # Never remove another assignment or an independent Branch Head grant.
    changed = db.execute(text("""
        UPDATE working_copy_assignments SET status='revoked', updated_at=now()
        WHERE organization_id=:org AND working_copy_id=:copy AND principal_id=:target
          AND assigned_by_principal_id=:owner AND status='active'
    """), args).rowcount
    if changed:
        db.execute(text("""
            DELETE FROM resource_grants g WHERE g.organization_id=:org AND g.resource_id=:ds
              AND g.principal_id=:target AND g.permissions='["dataset.create_working_copy"]'::jsonb
              AND NOT EXISTS (SELECT 1 FROM working_copy_assignments a
                JOIN working_copy_authorization w ON w.organization_id=a.organization_id
                  AND w.working_copy_id=a.working_copy_id
                WHERE a.organization_id=:org AND w.source_dataset_id=:ds
                  AND a.principal_id=:target AND a.status='active' AND w.status='active')
        """), args)
    db.execute(text('UPDATE dataset_copy_mandates SET copy_id=NULL WHERE '+_SCOPE+
                    ' AND delegate_id=:owner AND recipient_id=:target'), args)


def _assign(db, p, role, dataset):
    # Never replace an independent grant, even when the recipient is on the list.
    exists = db.execute(text("""
        SELECT 1 FROM resource_grants WHERE organization_id=:org AND resource_id=:ds
          AND principal_id=:target FOR SHARE
    """), p).first()
    if exists:
        raise AuthzError('This member already has independent access. Ask the Branch Head to review it.')
    version_id = dataset.current_version_id
    if role == LEAD:
        version_id = db.execute(text("""
            SELECT w.source_version FROM working_copy_assignments a
            JOIN working_copy_authorization w ON w.organization_id=a.organization_id
              AND w.working_copy_id=a.working_copy_id
            WHERE w.organization_id=:org AND w.source_dataset_id=:ds
              AND a.status='active' AND w.status='active' AND a.principal_id=:actor
              AND left(w.working_copy_id,6)='wc_dg_'
              AND w.created_by_principal_id=a.assigned_by_principal_id
            ORDER BY w.created_at DESC LIMIT 1 FOR SHARE OF a,w
        """), p).scalar_one_or_none()
    version = DatasetRepository(db).get_version(p['ds'], version_id) if version_id else None
    if not version or version.status != 'ready':
        raise AuthzError('An active assignment to a ready dataset version is required.')
    args = dict(p, version=version_id, copy='wc_dg_' + uuid.uuid4().hex[:29])
    for statement in (
        """INSERT INTO authorization_resources(organization_id,resource_id,resource_type,owner_principal_id)
            VALUES (:org,:copy,'working_copy',:actor)""",
        """INSERT INTO working_copy_authorization
              (organization_id,working_copy_id,source_dataset_id,source_version,created_by_principal_id)
            VALUES (:org,:copy,:ds,:version,:actor)""",
        """INSERT INTO working_copy_assignments
              (working_copy_id,organization_id,principal_id,assigned_by_principal_id)
            VALUES (:copy,:org,:target,:actor)""",
        """INSERT INTO resource_grants(organization_id,resource_id,principal_id,permissions)
            VALUES (:org,:ds,:target,'["dataset.create_working_copy"]'::jsonb)""",
        'UPDATE dataset_copy_mandates SET copy_id=:copy WHERE '+_SCOPE+
        ' AND delegate_id=:actor AND recipient_id=:target',
    ):
        db.execute(text(statement), args)


# Approval lives in the existing restricted resource ACL. Generic grant endpoints
# cannot issue these entries. Never interpret copy or upload authority as export.
_EXPORT = 'dataset.original_export:'


def _export_keys(p, people, manager):
    """A replacement version, branch transfer or reassignment invalidates approval."""
    member = people.get(manager)
    if not member or member['role'] != MANAGER or not p['version']:
        raise AuthzError('Active Manager assignment and published version required.')
    scope = [p['org'], p['ws'], p['loc'], p['ds'], p['version'], manager, sorted(member['assignments'])]

    def key(extra):
        return _EXPORT + hashlib.sha256(json.dumps(scope + extra).encode()).hexdigest()

    return key(['pending']), {
        uid: key(['approved', uid, sorted(person['assignments'])])
        for uid, person in people.items() if person['role'] == HEAD and uid != manager
    }


def _export_status(entries, pending, approvals):
    if any(value in entries for value in approvals.values()):
        return 'approved'
    return 'pending' if pending in entries else 'blocked'


def require_download(db, ctx, scope, dataset_id, version_id, current_version):
    roles = set(ctx.get('role_ids') or ())
    if MANAGER not in roles:
        if not roles.intersection({'organization_owner', HEAD, 'external_viewer'}):
            raise AuthzError('Original download denied.')
        return  # The normal original-read ACL has already been checked.
    if (roles != {MANAGER} or not scope.get('protected_original') or not scope.get('location_id')
            or not version_id or version_id != current_version):
        raise AuthzError('Only the approved current version can be downloaded.')
    p = dict(org=ctx['organization_id'], ws=ctx['workspace_id'], ds=dataset_id,
             loc=scope['location_id'], version=version_id, actor=ctx['principal_id'])
    pending, approvals = _export_keys(p, _members(db, p), p['actor'])
    entries = db.execute(text('''
        SELECT permissions FROM resource_grants WHERE organization_id=:org
        AND resource_id=:ds AND principal_id=:actor FOR SHARE
    '''), p).scalar_one_or_none() or []
    if _export_status(entries, pending, approvals) != 'approved':
        raise AuthzError('Branch Head approval is required to download this original.')


def _download_control(db, p, role, people, dataset, body):
    action = body['kind']
    version = dataset.current_version_id
    if role not in {HEAD, MANAGER} or not version or body.get('version') != version:
        raise AuthzError('Refresh the current branch dataset before managing downloads.')
    p = dict(p, version=version)
    managers = [uid for uid, person in people.items() if person['role'] == MANAGER
                and (role == HEAD or uid == p['actor'])]
    grants = dict(db.execute(text('''
        SELECT principal_id, permissions FROM resource_grants WHERE organization_id=:org
        AND resource_id=:ds AND principal_id=ANY(:managers) FOR UPDATE
    '''), dict(p, managers=managers)).all()) if managers else {}
    choices = []
    for uid in managers:
        pending, approvals = _export_keys(p, people, uid)
        status = _export_status(grants.get(uid, []), pending, approvals)
        choices.append(dict(recipient=uid, member=people[uid]['label'], status=status))
    if action == 'download_list':
        return {'choices': choices, 'review': role == HEAD}
    target = body.get('recipient')
    choice = next((item for item in choices if item['recipient'] == target), None)
    if not choice or not _export_transition(role, action, choice['status']):
        raise AuthzError('Download decision denied or already changed. Refresh and try again.')
    pending, approvals = _export_keys(p, people, target)
    entries = [v for v in grants.get(target, []) if not v.startswith(_EXPORT)]
    if action == 'download_request':
        entries.append(pending)
    elif action == 'download_approve':
        entries.append(approvals[p['actor']])
    db.execute(text('''
        INSERT INTO resource_grants(organization_id, resource_id, principal_id, permissions)
        VALUES (:org,:ds,:target,CAST(:entries AS jsonb))
        ON CONFLICT (organization_id,resource_id,principal_id)
        DO UPDATE SET permissions=EXCLUDED.permissions
    '''), dict(p, target=target, entries=json.dumps(entries)))
    db.execute(text('''
        INSERT INTO audit_events(event_id,organization_id,actor_principal_id,action,outcome,metadata)
        VALUES (:id,:org,:actor,:action,'succeeded',CAST(:metadata AS jsonb))
    '''), dict(p, id='evt_'+uuid.uuid4().hex, action='dataset.'+action,
               metadata=json.dumps(dict(dataset_id=p['ds'], location_id=p['loc'],
                                        version_id=version, recipient=target))))
    return {'success': True}


def _export_transition(role, action, status):
    return (role, action, status) in {
        (MANAGER, 'download_request', 'blocked'),
        (HEAD, 'download_approve', 'pending'),
        (HEAD, 'download_deny', 'pending'),
        (HEAD, 'download_revoke', 'approved'),
    }


def manage(claims, workspace, dataset_id, body):
    from core.db import SessionLocal
    from firebase_authz.supabase_provider import authorization_context, _authorize_dataset_in_context

    ctx = authorization_context(claims, workspace)
    roles = set(ctx.get('role_ids', []))
    if not ctx.get('workspace_authorized') or roles not in ({HEAD}, {MANAGER}, {LEAD}):
        raise AuthzError('No copy management authority.')
    role = next(iter(roles))
    if role == HEAD and 'dataset.manage_acl' not in ctx.get('permissions', []):
        raise AuthzError('Branch access management permission required.')
    action = 'dataset.create_working_copy' if role == LEAD else 'dataset.view_original'
    actor = ctx['principal_id']
    p = dict(org=ctx['organization_id'], ws=ctx['workspace_id'], ds=dataset_id, actor=actor)
    kind = body.get('kind', 'list')
    with SessionLocal.begin() as db:
        # Resolve membership once per request. Recheck scope and current grants
        # in the transaction that reads or changes this dataset's mandates.
        _authorize_dataset_in_context(claims, workspace, dataset_id, action, ctx, session=db)
        p['loc'] = db.execute(text("""
            SELECT location_id FROM dataset_authorization
            WHERE organization_id=:org AND dataset_id=:ds AND status='active' AND protected_original
            FOR NO KEY UPDATE
        """), p).scalar_one_or_none()
        dataset = DatasetRepository(db).get_by_id(dataset_id)
        if not p['loc'] or not dataset or dataset.organization_id != p['org'] or dataset.status != 'ready':
            raise AuthzError('An active branch dataset is required.')
        people = _members(db, p)
        if actor not in people or people[actor]['role'] != role:
            raise AuthzError('Active branch assignment required.')
        if kind in ('download_list', 'download_request', 'download_approve', 'download_deny', 'download_revoke'):
            return _download_control(db, p, role, people, dataset, body)
        rules = {(r['delegate_id'], r['recipient_id']): r for r in db.execute(text(
            'SELECT * FROM dataset_copy_mandates WHERE '+_SCOPE+' FOR UPDATE'), p).mappings()}
        choices = list(_choices(actor, people, rules))
        if kind == 'list':
            if role != HEAD and not choices:
                raise AuthzError('No current delegation for this dataset.')
            return {'choices': choices}
        who, target = body.get('delegate'), body.get('recipient')
        allow = body.get('allow')
        match = next((c for c in choices if c['kind'] == kind and c['delegate'] == who
                      and c['recipient'] == target), None)
        if not match or type(allow) is not bool:
            raise AuthzError('No authority for this recipient and dataset.')
        if match['active'] == allow:
            raise ValueError('The assignment changed. Refresh to view current access.')
        p.update(who=who, target=target)
        if kind == 'copy':
            if allow:
                _assign(db, p, role, dataset)
            else:
                _withdraw(db, p, rules[who, target])
        elif allow:
            db.execute(text("""
                INSERT INTO dataset_copy_mandates (organization_id,workspace_id,dataset_id,location_id,
                    issuer_id,delegate_id,recipient_id,delegate_role,recipient_role,parent_issuer)
                VALUES (:org,:ws,:ds,:loc,:actor,:who,:target,:dr,:rr,:parent)
            """), dict(p, dr=people[who]['role'], rr=people[target]['role'],
                       parent=rules[actor, target]['issuer_id'] if role == MANAGER else None))
        else:
            for key, row in rules.items():
                child = row['issuer_id'] == who and row['parent_issuer'] is not None and target in key
                if key == (who, target) or child:
                    _withdraw(db, p, row)
                    db.execute(text('DELETE FROM dataset_copy_mandates WHERE '+_SCOPE+
                                    ' AND delegate_id=:d AND recipient_id=:r'), dict(p, d=key[0], r=key[1]))
        db.execute(text("""
            INSERT INTO audit_events(event_id,organization_id,actor_principal_id,action,outcome,metadata)
            VALUES (:id,:org,:actor,:action,'succeeded',CAST(:metadata AS jsonb))
        """), dict(p, id='evt_'+uuid.uuid4().hex, action='dataset.copy.'+kind+('.grant' if allow else '.revoke'),
                   metadata=json.dumps(dict(dataset_id=dataset_id, delegate=who, recipient=target,
                                            location_id=p['loc']))))
        return {'success': True}
