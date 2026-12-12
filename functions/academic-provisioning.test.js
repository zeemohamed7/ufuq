import assert from 'node:assert/strict';
import {test} from 'node:test';
import {initialPasswordForNewAccount} from './academic-provisioning.js';

test('uses the shared test password only with the demo Auth and Firestore emulators', () => {
  assert.equal(initialPasswordForNewAccount({
    FUNCTIONS_EMULATOR: 'true',
    GCLOUD_PROJECT: 'demo-ufuq',
    FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099',
    FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080'
  }), '123456');
});

test('does not use the test password outside the demo emulator configuration', () => {
  const environments = [
    {GCLOUD_PROJECT: 'ufuq-production'},
    {
      FUNCTIONS_EMULATOR: 'true',
      GCLOUD_PROJECT: 'ufuq-production',
      FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099',
      FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080'
    },
    {
      FUNCTIONS_EMULATOR: 'true',
      GCLOUD_PROJECT: 'demo-ufuq',
      FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099'
    }
  ];

  for (const environment of environments) {
    assert.notEqual(initialPasswordForNewAccount(environment), '123456');
  }
});
