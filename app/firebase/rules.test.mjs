// F-117 Firestore 보안 규칙 테스트 — Firebase 에뮬레이터(demo- 프로젝트, 실제 프로젝트에 닿지 않는다)에서 node --test로.
//
// 저장소 루트에서(Java 21 필요 — PATH 기본 java가 8이면 앞에 둔다, PowerShell):
//   $env:JAVA_HOME='C:\Program Files\Android\Android Studio\jbr'; $env:Path="$env:JAVA_HOME\bin;$env:Path"
//   firebase emulators:exec --project demo-success-habits --config app/firebase/firebase.json --only firestore "npm --prefix app/firebase test"
//
// 수용 기준(docs/requirements/채팅.md): member가 아닌 uid는 방의 messages·members를 못 읽는다 / 남의 uid로 메시지를 못 만든다 /
// 501자 메시지·메시지 고치기·지우기 거부 / 남의 member 문서를 만들거나 지우지 못한다 / 방 목록 조회 거부.
import { after, before, beforeEach, describe, test } from 'node:test';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const here = dirname(fileURLToPath(import.meta.url));
const ROOM = 'ABCD2345';

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-success-habits',
    firestore: { rules: readFileSync(join(here, 'firestore.rules'), 'utf8') },
  });
});

after(async () => {
  await env?.cleanup();
});

// 방 하나 + member 'alice'(메시지 하나) — 규칙을 끄고 깔아 둔다.
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, `rooms/${ROOM}`), { createdAt: new Date(), createdBy: 'alice' });
    await setDoc(doc(db, `rooms/${ROOM}/members/alice`), { name: '앨리스', joinedAt: new Date() });
    await setDoc(doc(db, `rooms/${ROOM}/messages/m1`), { uid: 'alice', name: '앨리스', text: '안녕', at: new Date() });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const msg = (uid, text, name = '이름') => ({ uid, name, text, at: serverTimestamp() });

describe('읽기', () => {
  test('member는 messages·members를 읽는다', async () => {
    await assertSucceeds(getDocs(collection(as('alice'), `rooms/${ROOM}/messages`)));
    await assertSucceeds(getDocs(collection(as('alice'), `rooms/${ROOM}/members`)));
  });

  test('member가 아닌 uid는 messages·members를 못 읽는다(목록·문서 하나 둘 다)', async () => {
    const bob = as('bob');
    await assertFails(getDocs(collection(bob, `rooms/${ROOM}/messages`)));
    await assertFails(getDoc(doc(bob, `rooms/${ROOM}/messages/m1`)));
    await assertFails(getDocs(collection(bob, `rooms/${ROOM}/members`)));
    await assertFails(getDoc(doc(bob, `rooms/${ROOM}/members/alice`)));
  });

  test('로그인하지 않으면 방 문서도 못 읽는다', async () => {
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), `rooms/${ROOM}`)));
  });

  test('방 문서는 코드를 아는 로그인 사용자가 하나씩 읽는다 / 방 목록 조회는 거부', async () => {
    await assertSucceeds(getDoc(doc(as('bob'), `rooms/${ROOM}`)));
    await assertFails(getDocs(collection(as('bob'), 'rooms')));
    await assertFails(getDocs(collection(as('alice'), 'rooms')));
  });
});

describe('방', () => {
  test('방 만들기: 자기 uid·서버 시각·허용 코드로만 / 남의 uid·키 더하기·틀린 코드·있는 방 덮어쓰기 거부', async () => {
    const bob = as('bob');
    await assertSucceeds(setDoc(doc(bob, 'rooms/ZZZZ2345'), { createdAt: serverTimestamp(), createdBy: 'bob' }));
    await assertFails(setDoc(doc(bob, 'rooms/YYYY2345'), { createdAt: serverTimestamp(), createdBy: 'alice' }));
    await assertFails(setDoc(doc(bob, 'rooms/XXXX2345'), { createdAt: serverTimestamp(), createdBy: 'bob', memberCount: 1 }));
    await assertFails(setDoc(doc(bob, 'rooms/OOOO2345'), { createdAt: serverTimestamp(), createdBy: 'bob' })); // O는 허용 글자 아님
    await assertFails(setDoc(doc(bob, `rooms/${ROOM}`), { createdAt: serverTimestamp(), createdBy: 'bob' }));
  });
});

describe('members', () => {
  test('자기 uid로 들어가기는 된다 / 남의 member 문서는 못 만든다', async () => {
    const bob = as('bob');
    await assertSucceeds(setDoc(doc(bob, `rooms/${ROOM}/members/bob`), { name: '밥', joinedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(bob, `rooms/${ROOM}/members/carol`), { name: '캐럴', joinedAt: serverTimestamp() }));
  });

  test('없는 방·13자 닉네임·다른 키로는 못 들어간다', async () => {
    const bob = as('bob');
    await assertFails(setDoc(doc(bob, 'rooms/QQQQ2345/members/bob'), { name: '밥', joinedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(bob, `rooms/${ROOM}/members/bob`), { name: '가'.repeat(13), joinedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(bob, `rooms/${ROOM}/members/bob`), { name: '밥', joinedAt: serverTimestamp(), admin: true }));
  });

  test('남의 member 문서를 지우지 못한다 / 자기 것은 지운다(방 나가기)', async () => {
    await assertSucceeds(setDoc(doc(as('bob'), `rooms/${ROOM}/members/bob`), { name: '밥', joinedAt: serverTimestamp() }));
    await assertFails(deleteDoc(doc(as('bob'), `rooms/${ROOM}/members/alice`)));
    await assertSucceeds(deleteDoc(doc(as('alice'), `rooms/${ROOM}/members/alice`)));
  });

  test('닉네임 바꾸기: 자기 문서의 name만 / 남의 이름은 못 바꾼다', async () => {
    await assertSucceeds(updateDoc(doc(as('alice'), `rooms/${ROOM}/members/alice`), { name: '새이름' }));
    await assertFails(updateDoc(doc(as('alice'), `rooms/${ROOM}/members/alice`), { joinedAt: new Date(0) }));
    await assertSucceeds(setDoc(doc(as('bob'), `rooms/${ROOM}/members/bob`), { name: '밥', joinedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(as('bob'), `rooms/${ROOM}/members/alice`), { name: '해킹' }));
  });

  test('방 나간 사람은 다시 못 읽는다', async () => {
    await assertSucceeds(deleteDoc(doc(as('alice'), `rooms/${ROOM}/members/alice`)));
    await assertFails(getDocs(collection(as('alice'), `rooms/${ROOM}/messages`)));
  });
});

describe('messages', () => {
  test('member가 자기 uid로 1자·500자 글은 보낸다', async () => {
    const alice = as('alice');
    await assertSucceeds(addDoc(collection(alice, `rooms/${ROOM}/messages`), msg('alice', '가')));
    await assertSucceeds(addDoc(collection(alice, `rooms/${ROOM}/messages`), msg('alice', '가'.repeat(500))));
  });

  test('남의 uid로 메시지를 못 만든다', async () => {
    await assertFails(addDoc(collection(as('alice'), `rooms/${ROOM}/messages`), msg('bob', '사칭')));
  });

  test('501자·0자 글·다른 키·서버 시각 아님은 거부', async () => {
    const alice = as('alice');
    await assertFails(addDoc(collection(alice, `rooms/${ROOM}/messages`), msg('alice', '가'.repeat(501))));
    await assertFails(addDoc(collection(alice, `rooms/${ROOM}/messages`), msg('alice', '')));
    await assertFails(addDoc(collection(alice, `rooms/${ROOM}/messages`), { ...msg('alice', '안녕'), plan: '운동' }));
    await assertFails(addDoc(collection(alice, `rooms/${ROOM}/messages`), { ...msg('alice', '안녕'), at: new Date(0) }));
  });

  test('member가 아니면 못 보낸다', async () => {
    await assertFails(addDoc(collection(as('bob'), `rooms/${ROOM}/messages`), msg('bob', '안녕')));
  });

  test('메시지 고치기·지우기 거부(자기 메시지도)', async () => {
    const alice = as('alice');
    await assertFails(updateDoc(doc(alice, `rooms/${ROOM}/messages/m1`), { text: '고침' }));
    await assertFails(deleteDoc(doc(alice, `rooms/${ROOM}/messages/m1`)));
  });
});
