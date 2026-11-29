import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {initializeApp, deleteApp} from 'firebase-admin/app';
import {getFirestore} from 'firebase-admin/firestore';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {doc, getDoc, setDoc} from 'firebase/firestore';
import {createCommerceService} from '../src/commerce-service.js';

test('commerce webhook, transfer, retry, deletion and rules with isolated Firestore',
  {skip: !process.env.FIRESTORE_EMULATOR_HOST, timeout: 60000}, async () => {
    assert.match(process.env.FIRESTORE_EMULATOR_HOST, /^127\.0\.0\.1:/);
    const projectId = 'demo-eurotrex', suffix = Date.now();
    const app = initializeApp({projectId}, `commerce-${suffix}`), db = getFirestore(app);
    const ids = [`buyer-a-${suffix}`, `buyer-b-${suffix}`];
    const request = uid => ({auth: {uid, token: {email: `${uid}@example.test`, email_verified: true, auth_time: Date.now()/1000}}});
    const subscribers = new Map(); let reads = 0, failRemote = false;
    const deletedUsers = [];
    const service = createCommerceService({db,
      authService: {deleteUser: async uid => { deletedUsers.push(uid); }},
      apiKey: () => 'fixture', webhookSecret: () => 'fixture', appIds: () => ['fixture-app'],
      fetchImpl: async (url, options) => {
        if (failRemote) throw new Error('temporary-unavailable');
        const uid = decodeURIComponent(url.split('/').at(-1));
        if (options.method === 'DELETE') {
          if (!subscribers.has(uid)) return {ok: false, status: 404};
          subscribers.delete(uid);
          return {ok: true, status: 200};
        }
        reads++;
        return {ok: true, json: async () => ({subscriber: subscribers.get(uid) ?? {}})};
      },
    });
    const owned = {entitlements: {trail_cyprus_e4: {product_identifier: 'cyprus_e4_offline', expires_date: null}},
      non_subscriptions: {cyprus_e4_offline: [{is_sandbox: false}]}};
    const webhook = async (id, extra = {}, header = 'Bearer fixture') => {
      const response = {code: 200, status(code) {this.code=code; return this;}, json() {return this;}, end() {return this;}};
      await service.webhook({method: 'POST', get: () => header, body: {event: {
        id: `${suffix}-${id}`, app_id: 'fixture-app', type: 'NON_RENEWING_PURCHASE',
        app_user_id: ids[0], environment: 'PRODUCTION', ...extra,
      }}}, response);
      return response.code;
    };
    let rules;
    try {
      for (const uid of ids) await service.register(request(uid));
      subscribers.set(ids[0], owned);
      assert.equal(await webhook('unauthorized', {}, 'wrong'), 401);
      assert.equal(await webhook('purchase'), 200);
      assert.deepEqual((await db.doc(`commerceAccess/${ids[0]}`).get()).data().trailIds, ['cyprus-e4']);
      const initialReads = reads;
      assert.equal(await webhook('purchase'), 200); assert.equal(reads, initialReads);
      subscribers.delete(ids[0]); subscribers.set(ids[1], owned);
      assert.equal(await webhook('transfer', {type: 'TRANSFER', environment: null, app_user_id: undefined,
        transferred_from: [ids[0]], transferred_to: [ids[1]]}), 200);
      assert.deepEqual((await db.doc(`commerceAccess/${ids[0]}`).get()).data().trailIds, []);
      assert.deepEqual((await db.doc(`commerceAccess/${ids[1]}`).get()).data().trailIds, ['cyprus-e4']);
      // Sandbox delivery can never update production access.
      await webhook('sandbox', {environment: 'SANDBOX', app_user_id: ids[1]});
      assert.deepEqual((await db.doc(`commerceAccessSandbox/${ids[1]}`).get()).data().trailIds, []);
      assert.deepEqual((await db.doc(`commerceAccess/${ids[1]}`).get()).data().trailIds, ['cyprus-e4']);
      failRemote = true;
      assert.equal(await webhook('retry', {app_user_id: ids[1]}), 503);
      failRemote = false;
      await db.doc(`commerceAccess/${ids[1]}`).update({leaseUntil: 0});
      await service.retry();
      assert.equal(await webhook('retry', {app_user_id: ids[1]}), 200);
      await db.doc(`trailReports/commerce-preserved-${suffix}`).set({ownerId: 'anonymous-report-owner'});
      await db.doc(`admins/${ids[1]}`).set({role: 'fixture'});
      await assert.rejects(service.deleteAccount(request(ids[1])), {code: 'permission-denied'});
      await db.doc(`admins/${ids[1]}`).delete();
      const stale = request(ids[1]); stale.auth.token.auth_time -= 600;
      await assert.rejects(service.deleteAccount(stale), {code: 'failed-precondition'});
      assert.deepEqual(await service.deleteAccount(request(ids[1])), {deleted: false, pending: true});
      assert.deepEqual(deletedUsers, []);
      assert.equal((await db.doc(`commerceCustomers/${ids[1]}`).get()).data().deleting, true);
      await service.retry();
      assert.deepEqual(deletedUsers, [ids[1]]);
      assert.equal((await db.doc(`commerceCustomers/${ids[1]}`).get()).exists, false);
      assert.equal((await db.doc(`commerceAccess/${ids[1]}`).get()).exists, false);
      assert.equal((await db.doc(`trailReports/commerce-preserved-${suffix}`).get()).exists, true);

      rules = await initializeTestEnvironment({projectId, firestore: {rules: await readFile('../www/firestore.rules', 'utf8')}});
      const owner = rules.authenticatedContext(ids[0], {email: 'fixture@example.test', email_verified: true}).firestore();
      const other = rules.authenticatedContext('outsider', {email: 'other@example.test', email_verified: true}).firestore();
      const guest = rules.unauthenticatedContext().firestore();
      await assertSucceeds(getDoc(doc(owner, `commerceAccess/${ids[0]}`)));
      await assertFails(getDoc(doc(other, `commerceAccess/${ids[0]}`)));
      await assertFails(setDoc(doc(owner, `commerceAccess/${ids[0]}`), {trailIds: ['free-access']}));
      await assertFails(getDoc(doc(owner, `commerceAccessSandbox/${ids[0]}`)));
      await assertSucceeds(getDoc(doc(guest, 'commerceConfig/public')));
      await assertFails(setDoc(doc(owner, 'commerceConfig/public'), {salesEnabled: true}));
    } finally {
      if (rules) await rules.cleanup();
      await deleteApp(app);
    }
  });

test('queued deletion survives repeated acceptance, remote failure and partial local cleanup',
  {skip: !process.env.FIRESTORE_EMULATOR_HOST, timeout: 60000}, async () => {
    assert.match(process.env.FIRESTORE_EMULATOR_HOST, /^127\.0\.0\.1:/);
    const app = initializeApp({projectId: 'demo-eurotrex'}, `deletion-${Date.now()}`);
    const db = getFirestore(app), uid = `deletion-${Date.now()}`;
    const customer = db.doc(`commerceCustomers/${uid}`);
    const access = db.doc(`commerceAccess/${uid}`);
    const sandbox = db.doc(`commerceAccessSandbox/${uid}`);
    const request = {auth: {uid, token: {email: `${uid}@example.test`, email_verified: true,
      auth_time: Date.now() / 1000}}};
    let status = 200, authFailure = true, deletes = 0;
    const methods = [];
    const service = createCommerceService({db, apiKey: () => 'fixture',
      webhookSecret: () => 'fixture', appIds: () => ['fixture-app'],
      authService: {deleteUser: async () => {
        deletes++;
        if (authFailure) throw new Error('auth-unavailable');
        // Also tolerate an identity removed during a previous partial attempt.
        throw Object.assign(new Error('missing'), {code: 'auth/user-not-found'});
      }},
      fetchImpl: async (_url, options) => {
        methods.push(options.method);
        return {status, ok: status === 200};
      },
    });
    try {
      await customer.set({deleting: false});
      await access.set({trailIds: ['cyprus-e4']});
      await sandbox.set({trailIds: ['cyprus-e4']});
      assert.deepEqual(await service.deleteAccount(request), {deleted: false, pending: true});
      await service.retry(); // A second 200 is still pending, not complete.
      assert.equal((await customer.get()).data().deleting, true);
      assert.equal(deletes, 0);
      await assert.rejects(service.register(request), {code: 'failed-precondition'});
      status = 503;
      await assert.rejects(service.retry(), /commerce-retry-incomplete/);
      assert.equal((await customer.get()).data().deleting, true);
      assert.equal((await access.get()).exists, true);
      assert.equal((await sandbox.get()).exists, true);
      assert.equal(deletes, 0);
      status = 404;
      await assert.rejects(service.retry(), /commerce-retry-incomplete/);
      assert.equal((await customer.get()).data().deleting, true);
      assert.equal((await access.get()).exists, false);
      assert.equal((await sandbox.get()).exists, false);
      authFailure = false;
      assert.deepEqual(await service.deleteAccount(request), {deleted: true, pending: false});
      assert.equal((await customer.get()).exists, false);
      assert.equal(deletes, 2);
      assert.deepEqual(methods, ['DELETE', 'DELETE', 'DELETE', 'DELETE', 'DELETE']);
      await service.retry(); // Finished jobs are not retried or recreated.
      assert.equal(methods.length, 5);
    } finally {
      await Promise.all([customer.delete(), access.delete(), sandbox.delete()]);
      await deleteApp(app);
    }
  });
