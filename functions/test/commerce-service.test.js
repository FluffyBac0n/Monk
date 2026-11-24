import test from 'node:test';
import assert from 'node:assert/strict';
import {authorizedWebhook, verifiedCustomer, subscriberTrails, eventCustomers} from '../src/commerce-service.js';

test('webhook auth rejects missing, malformed and wrong secrets', () => {
  assert.equal(authorizedWebhook('Bearer correct', 'correct'), true);
  for (const header of [undefined, '', 'correct', 'Bearer wrong', 'Bearer correct ']) {
    assert.equal(authorizedWebhook(header, 'correct'), false);
  }
  assert.equal(authorizedWebhook('Bearer ', ''), false);
});
test('customer operations require verified email and deletion requires fresh authentication', () => {
  const now = 1800000000000;
  const request = {auth: {uid: 'customer', token: {email: 'test@example.test', email_verified: true, auth_time: now / 1000 - 20}}};
  assert.equal(verifiedCustomer(request, {recent: true, now}), 'customer');
  assert.throws(() => verifiedCustomer({}));
  assert.throws(() => verifiedCustomer({auth: {...request.auth, token: {...request.auth.token, email_verified: false}}}));
  for (const auth_time of [undefined, now / 1000 - 301, now / 1000 + 100]) {
    assert.throws(() => verifiedCustomer({auth: {...request.auth, token: {...request.auth.token, auth_time}}}, {recent: true, now}));
  }
});
test('mirror uses active known entitlements and never grants sandbox ownership in production', () => {
  const subscriber = {
    entitlements: {trail_cyprus_e4: {product_identifier: 'cyprus_e4_offline', expires_date: null}},
    non_subscriptions: {cyprus_e4_offline: [{is_sandbox: true}]},
  };
  assert.deepEqual(subscriberTrails(subscriber, 'PRODUCTION'), []);
  assert.deepEqual(subscriberTrails(subscriber, 'SANDBOX'), ['cyprus-e4']);
  subscriber.non_subscriptions.cyprus_e4_offline = [{is_sandbox: false}];
  assert.deepEqual(subscriberTrails(subscriber, 'PRODUCTION'), ['cyprus-e4']);
  subscriber.entitlements.trail_cyprus_e4.expires_date = '2000-01-01';
  assert.deepEqual(subscriberTrails(subscriber, 'PRODUCTION'), []);
  subscriber.entitlements = {};
  assert.deepEqual(subscriberTrails(subscriber, 'PRODUCTION'), []);
});
test('transfer refreshes both owners and aliases without accepting anonymous IDs as Firebase users', () => {
  assert.deepEqual(eventCustomers({app_user_id: 'new', transferred_from: ['old'],
    transferred_to: ['new'], aliases: ['$RCAnonymousID:abc', 'old', 'bad/path']}), ['new', 'old']);
});
