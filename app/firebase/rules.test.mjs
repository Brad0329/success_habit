// F-117 Firestore 보안 규칙 테스트 — Firebase 에뮬레이터(demo- 프로젝트, 실제 프로젝트에 닿지 않는다)에서 node --test로.
//
// 저장소 루트에서(Java 21 필요 — PATH 기본 java가 8이면 앞에 둔다, PowerShell):
//   $env:JAVA_HOME='C:\Program Files\Android\Android Studio\jbr'; $env:Path="$env:JAVA_HOME\bin;$env:Path"
//   firebase emulators:exec --project demo-success-habits --config app/firebase/firebase.json --only firestore "npm --prefix app/firebase test"
//
// 수용 기준(docs/requirements/채팅.md): member가 아닌 uid는 방의 messages·members를 못 읽는다 / 남의 uid로 메시지를 못 만든다 /
// 501자 메시지·메시지 고치기·지우기 거부 / 남의 member 문서를 만들거나 지우지 못한다 / 방 목록 조회 거부.
// 2026-12-18 F-117 바뀜(마지막 사람이 나가면 방을 지운다): memberCount 2 이상인 방의 메시지·방을 member가 못 지운다 / 1이고 member면 지운다 /
// member 아니면 못 지운다 / memberCount를 member 문서 없이·±1이 아닌 값으로 바꾸기 거부 / member 문서를 memberCount 변경 없이 만들거나 지우기 거부 /
// 방을 memberCount 1이 아닌 값으로 만들기 거부. 들어가기·나가기·만들기는 앱처럼 batch로 한다.
import { after, before, beforeEach, describe, test } from 'node:test';
import assert from 'node:assert/strict';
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
  increment,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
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

// 방 하나(memberCount 1) + member 'alice'(메시지 하나) — 규칙을 끄고 깔아 둔다.
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, `rooms/${ROOM}`), { createdAt: new Date(), createdBy: 'alice', memberCount: 1 });
    await setDoc(doc(db, `rooms/${ROOM}/members/alice`), { name: '앨리스', joinedAt: new Date() });
    await setDoc(doc(db, `rooms/${ROOM}/messages/m1`), { uid: 'alice', name: '앨리스', text: '안녕', at: new Date() });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const msg = (uid, text, name = '이름') => ({ uid, name, text, at: serverTimestamp() });
const member = (name = '이름') => ({ name, joinedAt: serverTimestamp() });

// 앱의 batch 흐름(lib/chat_room.dart)과 같은 모양.
function joinRoom(db, uid, code = ROOM, name = '이름') {
  const b = writeBatch(db);
  b.set(doc(db, `rooms/${code}/members/${uid}`), member(name));
  b.update(doc(db, `rooms/${code}`), { memberCount: increment(1) });
  return b.commit();
}

function leaveRoom(db, uid, code = ROOM) {
  const b = writeBatch(db);
  b.delete(doc(db, `rooms/${code}/members/${uid}`));
  b.update(doc(db, `rooms/${code}`), { memberCount: increment(-1) });
  return b.commit();
}

function create(db, uid, code, room = {}) {
  const b = writeBatch(db);
  b.set(doc(db, `rooms/${code}`), { createdAt: serverTimestamp(), createdBy: uid, memberCount: 1, ...room });
  b.set(doc(db, `rooms/${code}/members/${uid}`), member());
  return b.commit();
}

// 마지막 사람의 마지막 batch — 내 member 문서 + 방 문서.
function removeRoom(db, uid, code = ROOM) {
  const b = writeBatch(db);
  b.delete(doc(db, `rooms/${code}/members/${uid}`));
  b.delete(doc(db, `rooms/${code}`));
  return b.commit();
}

const count = async () => {
  let n;
  await env.withSecurityRulesDisabled(async (ctx) => {
    n = (await getDoc(doc(ctx.firestore(), `rooms/${ROOM}`))).data()?.memberCount;
  });
  return n;
};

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
    await assertSucceeds(create(bob, 'bob', 'ZZZZ2345'));
    await assertFails(create(bob, 'bob', 'YYYY2345', { createdBy: 'alice' }));
    await assertFails(create(bob, 'bob', 'XXXX2345', { admin: true }));
    await assertFails(create(bob, 'bob', 'OOOO2345')); // O는 허용 글자 아님
    await assertFails(create(bob, 'bob', ROOM));
  });

  test('방을 memberCount 1이 아닌 값으로·내 member 문서 없이 만들기 거부', async () => {
    const bob = as('bob');
    await assertFails(create(bob, 'bob', 'XXXX2345', { memberCount: 2 }));
    await assertFails(create(bob, 'bob', 'XXXX2346', { memberCount: 0 }));
    await assertFails(setDoc(doc(bob, 'rooms/XXXX2347'), { createdAt: serverTimestamp(), createdBy: 'bob', memberCount: 1 }));
    await assertFails(setDoc(doc(bob, 'rooms/XXXX2348'), { createdAt: serverTimestamp(), createdBy: 'bob' })); // memberCount 없음
  });

  test('memberCount를 member 문서 없이 바꾸거나 ±1이 아닌 값으로 바꾸기 거부 / 다른 키 고치기 거부', async () => {
    await assertSucceeds(joinRoom(as('bob'), 'bob'));
    await assertFails(updateDoc(doc(as('bob'), `rooms/${ROOM}`), { memberCount: increment(1) })); // member 문서 변경 없음
    await assertFails(updateDoc(doc(as('carol'), `rooms/${ROOM}`), { memberCount: increment(-1) }));
    const carol = as('carol');
    const b = writeBatch(carol);
    b.set(doc(carol, `rooms/${ROOM}/members/carol`), member());
    b.update(doc(carol, `rooms/${ROOM}`), { memberCount: increment(2) });
    await assertFails(b.commit());
    const bob = as('bob');
    const c = writeBatch(bob);
    c.delete(doc(bob, `rooms/${ROOM}/members/bob`));
    c.update(doc(bob, `rooms/${ROOM}`), { memberCount: 0 });
    await assertFails(c.commit());
    await assertFails(updateDoc(doc(as('alice'), `rooms/${ROOM}`), { createdBy: 'bob' }));
    assert.equal(await count(), 2);
  });

  test('memberCount 2 이상인 방은 member도 못 지운다 / 1이고 member면 지운다 / member 아니면 못 지운다', async () => {
    await assertSucceeds(joinRoom(as('bob'), 'bob'));
    await assertFails(removeRoom(as('alice'), 'alice')); // 2명
    await assertSucceeds(leaveRoom(as('bob'), 'bob'));
    await assertFails(removeRoom(as('bob'), 'bob')); // member 아님
    await assertFails(deleteDoc(doc(as('alice'), `rooms/${ROOM}`))); // 내 member 문서를 같이 안 지움
    await assertSucceeds(removeRoom(as('alice'), 'alice'));
  });

  test('마지막 사람이 아니면 방을 못 남긴 채 1 아래로 못 나간다(−1로 0 거부)', async () => {
    await assertFails(leaveRoom(as('alice'), 'alice'));
    assert.equal(await count(), 1);
  });

  test('memberCount 없는 옛 방은 들어가기·나가기 거부', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'rooms/OLDR2345'), { createdAt: new Date(), createdBy: 'alice' });
      await setDoc(doc(ctx.firestore(), 'rooms/OLDR2345/members/alice'), { name: '앨리스', joinedAt: new Date() });
    });
    await assertFails(joinRoom(as('bob'), 'bob', 'OLDR2345'));
    await assertFails(leaveRoom(as('alice'), 'alice', 'OLDR2345'));
  });
});

describe('members', () => {
  test('자기 uid로 들어가기는 된다 / 남의 member 문서는 못 만든다', async () => {
    const bob = as('bob');
    await assertSucceeds(joinRoom(bob, 'bob', ROOM, '밥'));
    const b = writeBatch(bob);
    b.set(doc(bob, `rooms/${ROOM}/members/carol`), member('캐럴'));
    b.update(doc(bob, `rooms/${ROOM}`), { memberCount: increment(1) });
    await assertFails(b.commit());
    assert.equal(await count(), 2);
  });

  test('없는 방·13자 닉네임·다른 키로는 못 들어간다', async () => {
    const bob = as('bob');
    await assertFails(joinRoom(bob, 'bob', 'QQQQ2345'));
    await assertFails(joinRoom(bob, 'bob', ROOM, '가'.repeat(13)));
    const b = writeBatch(bob);
    b.set(doc(bob, `rooms/${ROOM}/members/bob`), { ...member('밥'), admin: true });
    b.update(doc(bob, `rooms/${ROOM}`), { memberCount: increment(1) });
    await assertFails(b.commit());
  });

  test('member 문서를 memberCount 변경 없이 만들거나 지우기 거부', async () => {
    await assertFails(setDoc(doc(as('bob'), `rooms/${ROOM}/members/bob`), member('밥')));
    await assertSucceeds(joinRoom(as('bob'), 'bob'));
    await assertFails(deleteDoc(doc(as('bob'), `rooms/${ROOM}/members/bob`)));
    assert.equal(await count(), 2);
  });

  test('남의 member 문서를 지우지 못한다 / 자기 것은 지운다(방 나가기)', async () => {
    await assertSucceeds(joinRoom(as('bob'), 'bob'));
    await assertFails(leaveRoom(as('bob'), 'alice'));
    await assertSucceeds(leaveRoom(as('alice'), 'alice'));
    assert.equal(await count(), 1);
  });

  test('닉네임 바꾸기: 자기 문서의 name만 / 남의 이름은 못 바꾼다', async () => {
    await assertSucceeds(updateDoc(doc(as('alice'), `rooms/${ROOM}/members/alice`), { name: '새이름' }));
    await assertFails(updateDoc(doc(as('alice'), `rooms/${ROOM}/members/alice`), { joinedAt: new Date(0) }));
    await assertSucceeds(joinRoom(as('bob'), 'bob', ROOM, '밥'));
    await assertFails(updateDoc(doc(as('bob'), `rooms/${ROOM}/members/alice`), { name: '해킹' }));
  });

  test('방 나간 사람은 다시 못 읽는다', async () => {
    await assertSucceeds(joinRoom(as('bob'), 'bob'));
    await assertSucceeds(leaveRoom(as('alice'), 'alice'));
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

  test('메시지 고치기 거부 / 지우기는 남은 사람이 2명 이상이면 거부(자기 메시지도)', async () => {
    const alice = as('alice');
    await assertFails(updateDoc(doc(alice, `rooms/${ROOM}/messages/m1`), { text: '고침' }));
    await assertSucceeds(joinRoom(as('bob'), 'bob'));
    await assertFails(deleteDoc(doc(alice, `rooms/${ROOM}/messages/m1`)));
    await assertFails(deleteDoc(doc(as('bob'), `rooms/${ROOM}/messages/m1`)));
  });

  test('memberCount 1이고 member면 메시지를 지운다 / member 아니면 못 지운다', async () => {
    await assertFails(deleteDoc(doc(as('bob'), `rooms/${ROOM}/messages/m1`)));
    await assertSucceeds(deleteDoc(doc(as('alice'), `rooms/${ROOM}/messages/m1`)));
  });
});
