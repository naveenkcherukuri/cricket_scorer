// Security rules tests, run against the Firestore emulator:
//   cd firestore_tests && npm test
import { after, before, beforeEach, describe, test } from 'node:test';
import { readFileSync } from 'node:fs';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  collection,
  setDoc,
  updateDoc,
  writeBatch,
  serverTimestamp,
  Timestamp,
} from 'firebase/firestore';

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-cricscorer',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 8085,
    },
  });
});

after(() => env.cleanup());
beforeEach(() => env.clearFirestore());
after(() => dbs.clear());

const dbs = new Map();
/** One Firestore client per signed-in user, as each phone would have. */
const db = (uid) => {
  if (!dbs.has(uid)) {
    dbs.set(
      uid,
      env.authenticatedContext(uid, { email: `${uid}@x.com`, email_verified: true }).firestore(),
    );
  }
  return dbs.get(uid);
};

/** The app admin, by email (see isAdmin() in the rules). */
const admin = () => {
  if (!dbs.has('admin')) {
    dbs.set(
      'admin',
      env.authenticatedContext('admin', {
        email: 'chnk.naveen@gmail.com',
        email_verified: true,
      }).firestore(),
    );
  }
  return dbs.get('admin');
};

/** Lets `uid` create clubs, as the admin would. */
async function approve(uid) {
  await env.withSecurityRulesDisabled((ctx) =>
    setDoc(doc(ctx.firestore(), `approved/${uid}@x.com`), { addedAt: 1 }),
  );
}

/** Creates club c1 owned by `owner`, the way the app does: one batch. */
async function createClub(owner = 'alice', code = 'ABC123') {
  await approve(owner);
  const b = writeBatch(db(owner));
  b.set(doc(db(owner), 'clubs/c1'), {
    name: 'Sunday XI',
    ownerUid: owner,
    inviteCode: code,
    createdAt: 'now',
  });
  b.set(doc(db(owner), `clubs/c1/members/${owner}`), {
    role: 'owner',
    name: 'Alice',
    email: 'a@x.com',
  });
  b.set(doc(db(owner), `invites/${code}`), { clubId: 'c1', clubName: 'Sunday XI' });
  await b.commit();
}

/** Asks to join with `code`. */
function requestJoin(uid, code = 'ABC123') {
  return setDoc(doc(db(uid), `clubs/c1/requests/${uid}`), {
    name: uid,
    email: `${uid}@x.com`,
    inviteCode: code,
    at: serverTimestamp(),
  });
}

/** The owner approves `uid`'s request: member added, request removed. */
function approveJoin(uid, owner = 'alice') {
  const b = writeBatch(db(owner));
  b.set(doc(db(owner), `clubs/c1/members/${uid}`), {
    role: 'viewer',
    name: uid,
    email: `${uid}@x.com`,
  });
  b.delete(doc(db(owner), `clubs/c1/requests/${uid}`));
  return b.commit();
}

/** Joins as a viewer the full way: request, then the owner approves. */
async function join(uid, code = 'ABC123') {
  await requestJoin(uid, code);
  await approveJoin(uid);
}

async function promote(uid) {
  await updateDoc(doc(db('alice'), `clubs/c1/members/${uid}`), { role: 'scorer' });
}

describe('who may create clubs', () => {
  const club = (owner) => {
    const b = writeBatch(db(owner));
    b.set(doc(db(owner), 'clubs/cx'), { name: 'X', ownerUid: owner, inviteCode: 'Q' });
    b.set(doc(db(owner), `clubs/cx/members/${owner}`), { role: 'owner', name: '', email: '' });
    return b.commit();
  };

  test('a stranger who signs in cannot create a club', async () => {
    await assertFails(club('mallory'));
  });

  test('an approved account can', async () => {
    await approve('bob');
    await assertSucceeds(club('bob'));
  });

  test('the admin manages the list; others cannot', async () => {
    await assertSucceeds(setDoc(doc(admin(), 'approved/eve@x.com'), { addedAt: 1 }));
    await assertSucceeds(getDocs(collection(admin(), 'approved')));
    await assertFails(setDoc(doc(db('eve'), 'approved/mallory@x.com'), { addedAt: 1 }));
    await assertFails(getDocs(collection(db('eve'), 'approved')));
    // Eve can see she is approved, but not who else is.
    await assertSucceeds(getDoc(doc(db('eve'), 'approved/eve@x.com')));
    await assertFails(getDoc(doc(db('eve'), 'approved/bob@x.com')));
    await assertSucceeds(deleteDoc(doc(admin(), 'approved/eve@x.com')));
  });

  test('user documents hold only the club lists', async () => {
    await assertSucceeds(setDoc(doc(db('bob'), 'users/bob'), { clubs: {}, pending: {} }));
    await assertFails(setDoc(doc(db('bob'), 'users/bob'), { junk: 'x'.repeat(1000) }));
  });
});

describe('creating and joining a club', () => {
  test('the creator becomes owner in one batch', async () => {
    await assertSucceeds(createClub());
  });

  test('nobody can create a club in someone else\'s name', async () => {
    await assertFails(
      setDoc(doc(db('mallory'), 'clubs/c2'), { name: 'X', ownerUid: 'alice', inviteCode: 'Z' }),
    );
  });

  test('joining with the right code makes you a viewer', async () => {
    await createClub();
    await assertSucceeds(join('bob'));
    const m = await getDoc(doc(db('bob'), 'clubs/c1/members/bob'));
    if (m.data().role !== 'viewer') throw new Error('expected viewer');
  });

  test('a wrong code is refused; nobody adds themselves as a member', async () => {
    await createClub();
    await assertFails(requestJoin('bob', 'WRONG1'));
    for (const role of ['viewer', 'scorer', 'owner']) {
      await assertFails(
        setDoc(doc(db('bob'), 'clubs/c1/members/bob'), {
          role, name: 'b', email: 'b', inviteCode: 'ABC123',
        }),
      );
    }
  });

  test('a request waits for the owner, who approves or declines', async () => {
    await createClub();
    await assertSucceeds(requestJoin('bob'));
    // Bob can't read the club yet, but can see his own request.
    await assertFails(getDoc(doc(db('bob'), 'clubs/c1')));
    await assertSucceeds(getDoc(doc(db('bob'), 'clubs/c1/requests/bob')));
    await assertSucceeds(getDoc(doc(db('bob'), 'clubs/c1/members/bob')));
    // Only the owner lists requests and approves.
    await assertSucceeds(getDocs(collection(db('alice'), 'clubs/c1/requests')));
    await assertFails(getDocs(collection(db('bob'), 'clubs/c1/requests')));
    await requestJoin('carol');
    await assertFails(approveJoin('carol', 'bob'));
    await assertSucceeds(approveJoin('bob'));
    await assertSucceeds(getDoc(doc(db('bob'), 'clubs/c1')));
    // Declining: the owner deletes the request.
    await assertSucceeds(deleteDoc(doc(db('alice'), 'clubs/c1/requests/carol')));
  });

  test('the owner can only add someone who asked', async () => {
    await createClub();
    await assertFails(
      setDoc(doc(db('alice'), 'clubs/c1/members/dave'), {
        role: 'viewer', name: 'd', email: 'd',
      }),
    );
  });

  test('a request needs a server time and nothing extra', async () => {
    await createClub();
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/requests/bob'), {
        name: 'b', email: 'b', inviteCode: 'ABC123', at: 5,
      }),
    );
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/requests/carol'), {
        name: 'b', email: 'b', inviteCode: 'ABC123', at: serverTimestamp(),
      }),
    );
  });

  test('you cannot add someone else as a member', async () => {
    await createClub();
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/members/carol'), {
        role: 'viewer', name: 'c', email: 'c', inviteCode: 'ABC123',
      }),
    );
  });

  test('invite codes can be read one at a time but not listed', async () => {
    await createClub();
    await assertSucceeds(getDoc(doc(db('bob'), 'invites/ABC123')));
    await assertFails(getDocs(collection(db('bob'), 'invites')));
  });

  test('signed-out users can read nothing', async () => {
    await createClub();
    const anon = env.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(anon, 'clubs/c1')));
    await assertFails(getDoc(doc(anon, 'invites/ABC123')));
  });
});

describe('roles', () => {
  beforeEach(async () => {
    await createClub();
    await join('bob');
  });

  test('outsiders cannot read the club', async () => {
    await assertFails(getDoc(doc(db('mallory'), 'clubs/c1')));
    await assertFails(getDocs(collection(db('mallory'), 'clubs/c1/players')));
  });

  test('viewers can read but not change players, teams or matches', async () => {
    await assertSucceeds(getDocs(collection(db('bob'), 'clubs/c1/players')));
    await assertFails(setDoc(doc(db('bob'), 'clubs/c1/players/p1'), { name: 'Ann' }));
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/teams/t1'), { name: 'Lions', playerIds: [] }),
    );
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), {
        match: {}, status: 'live', scorerUid: 'bob',
      }),
    );
  });

  test('viewers cannot promote themselves', async () => {
    await assertFails(updateDoc(doc(db('bob'), 'clubs/c1/members/bob'), { role: 'scorer' }));
  });

  test('the owner promotes; scorers can then edit', async () => {
    await assertSucceeds(promote('bob'));
    await assertSucceeds(setDoc(doc(db('bob'), 'clubs/c1/players/p1'), { name: 'Ann' }));
  });

  test('the owner cannot be made owner of again, nor demote themselves', async () => {
    await assertFails(updateDoc(doc(db('alice'), 'clubs/c1/members/bob'), { role: 'owner' }));
    await assertFails(updateDoc(doc(db('alice'), 'clubs/c1/members/alice'), { role: 'viewer' }));
  });

  test('members can leave; the owner cannot; the owner can remove', async () => {
    await join('carol');
    await assertSucceeds(deleteDoc(doc(db('bob'), 'clubs/c1/members/bob')));
    await assertFails(deleteDoc(doc(db('alice'), 'clubs/c1/members/alice')));
    await assertSucceeds(deleteDoc(doc(db('alice'), 'clubs/c1/members/carol')));
  });

  test('player documents only hold a name', async () => {
    await promote('bob');
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/players/p1'), { name: 'Ann', stats: { runs: 999 } }),
    );
    await assertFails(setDoc(doc(db('bob'), 'clubs/c1/players/p1'), { name: '' }));
  });
});

describe('matches', () => {
  beforeEach(async () => {
    await createClub();
    await join('bob');
    await join('carol');
    await promote('bob');
    await promote('carol');
  });

  const live = (scorerUid, version = 1, id = 'm1', createdBy = scorerUid) => ({
    match: { id },
    status: 'live',
    scorerUid,
    createdBy,
    version,
  });

  /** `uid` asks to score m1. */
  const ask = (uid, matchId = 'm1') =>
    setDoc(doc(db(uid), `clubs/c1/scoreRequests/${uid}`), {
      matchId, name: uid, at: serverTimestamp(),
    });

  /** `to` asks; `from` (the scorer) hands m1 over in one batch. */
  const handOver = async (from, to) => {
    await ask(to);
    const b = writeBatch(db(from));
    b.update(doc(db(from), 'clubs/c1/matches/m1'), { scorerUid: to });
    b.delete(doc(db(from), `clubs/c1/scoreRequests/${to}`));
    return b.commit();
  };

  /** Puts data in place as if written earlier (rules off). */
  const seed = (path, data) =>
    env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), path), data));

  const ago = (seconds) => Timestamp.fromMillis(Date.now() - seconds * 1000);

  test('asking needs a live match someone else is scoring', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await assertFails(ask('bob'), 'the scorer');
    await assertFails(ask('carol', 'nope'));
    await assertFails(ask('mallory'));
    await assertSucceeds(ask('carol'));
    await assertFails(
      setDoc(doc(db('carol'), 'clubs/c1/scoreRequests/dave'), {
        matchId: 'm1', name: 'x', at: serverTimestamp(),
      }),
    );
    // The scorer may decline (delete) it; so may Carol herself.
    await assertSucceeds(deleteDoc(doc(db('bob'), 'clubs/c1/scoreRequests/carol')));
  });

  test('hand-over only to someone who asked, only by the scorer', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await assertFails(
      updateDoc(doc(db('bob'), 'clubs/c1/matches/m1'), { scorerUid: 'carol' }),
    );
    await ask('carol');
    await assertFails(
      updateDoc(doc(db('alice'), 'clubs/c1/matches/m1'), { scorerUid: 'carol' }),
    );
    await assertSucceeds(handOver('bob', 'carol'));
  });

  test('a club viewer handed the match can score it, not start one', async () => {
    await join('dave');
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await assertSucceeds(handOver('bob', 'dave'));
    await assertSucceeds(
      setDoc(doc(db('dave'), 'clubs/c1/matches/m1'), live('dave', 2, 'm1', 'bob')),
    );
    await assertSucceeds(
      setDoc(doc(db('dave'), 'clubs/c1/presence/dave'), {
        matchId: 'm1', role: 'scoring', name: 'd', at: serverTimestamp(),
      }),
    );
    await assertFails(
      setDoc(doc(db('dave'), 'clubs/c1/matches/m9'), live('dave', 1, 'm9')),
    );
    await assertFails(
      setDoc(doc(db('dave'), 'clubs/c1/presence/dave'), {
        matchId: 'm9', role: 'scoring', name: 'd', at: serverTimestamp(),
      }),
    );
  });

  test('whoever started it, or the club owner, takes it back any time', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await handOver('bob', 'carol');
    await assertSucceeds(
      updateDoc(doc(db('bob'), 'clubs/c1/matches/m1'), { scorerUid: 'bob' }),
    );
    await assertSucceeds(
      updateDoc(doc(db('alice'), 'clubs/c1/matches/m1'), { scorerUid: 'alice' }),
    );
    // Taking back is only ever for yourself.
    await assertFails(
      updateDoc(doc(db('bob'), 'clubs/c1/matches/m1'), { scorerUid: 'carol' }),
    );
  });

  test('scorer away: an old request may take over', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    const takeOver = () =>
      updateDoc(doc(db('carol'), 'clubs/c1/matches/m1'), { scorerUid: 'carol' });
    // Fresh request: wait for the scorer.
    await ask('carol');
    await assertFails(takeOver());
    // A minute later, but Bob still has it open: no.
    await seed('clubs/c1/scoreRequests/carol', { matchId: 'm1', name: 'c', at: ago(70) });
    await seed('clubs/c1/presence/bob', {
      matchId: 'm1', role: 'scoring', name: 'b', at: ago(10),
    });
    await assertFails(takeOver());
    // Bob's phone went quiet 2 minutes ago: yes.
    await seed('clubs/c1/presence/bob', {
      matchId: 'm1', role: 'scoring', name: 'b', at: ago(120),
    });
    await assertSucceeds(takeOver());
  });

  test('scorer away: no presence at all counts as away', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await seed('clubs/c1/scoreRequests/carol', { matchId: 'm1', name: 'c', at: ago(70) });
    await assertSucceeds(
      updateDoc(doc(db('carol'), 'clubs/c1/matches/m1'), { scorerUid: 'carol' }),
    );
  });

  test('a scorer starts a match as its scorer, not as someone else', async () => {
    await assertFails(setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('carol')));
    await assertSucceeds(setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob')));
  });

  test('only the match\'s scorer updates it, unless taking it over', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await assertSucceeds(
      updateDoc(doc(db('bob'), 'clubs/c1/matches/m1'), {
        match: { id: 'm1', balls: 1 },
        version: 2,
      }),
    );
    // Carol cannot score on Bob's match...
    await assertFails(
      updateDoc(doc(db('carol'), 'clubs/c1/matches/m1'), {
        match: { id: 'm1', balls: 2 },
        version: 3,
      }),
    );
    // ...nor simply take it over: she has to ask.
    await assertFails(
      updateDoc(doc(db('carol'), 'clubs/c1/matches/m1'), { scorerUid: 'carol' }),
    );
    await assertSucceeds(handOver('bob', 'carol'));
  });

  test('after a hand-over the old scorer\'s writes are refused', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await handOver('bob', 'carol');
    // Bob comes back online with queued balls: refused, and he can't take
    // it back by writing the whole match as his.
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), {
        ...live('bob'),
        match: { id: 'm1', balls: 7 },
      }),
    );
    await assertFails(
      updateDoc(doc(db('bob'), 'clubs/c1/matches/m1'), { match: { id: 'm1', balls: 9 } }),
    );
    // A takeover changes nothing but the scorer.
    await assertFails(
      updateDoc(doc(db('bob'), 'clubs/c1/matches/m1'), {
        scorerUid: 'bob', match: { id: 'm1', balls: 0 },
      }),
    );
  });

  test('a finished match is never rewritten', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), { ...live('bob'), status: 'done' });
    await assertFails(setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob')));
    await assertFails(
      updateDoc(doc(db('carol'), 'clubs/c1/matches/m1'), { scorerUid: 'carol' }),
    );
  });

  test('the scorer finishes their live match', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await assertSucceeds(
      setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), {
        ...live('bob', 2),
        status: 'done',
      }),
    );
  });

  test('a write must be exactly the next version', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob', 1));
    // A stale or skipped version never lands.
    const stale = { ...live('bob', 1), match: { id: 'm1', balls: 9 } };
    await assertFails(setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), stale));
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), { ...stale, version: 3 }),
    );
    await assertSucceeds(setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob', 2)));
  });

  test('viewers follow live matches', async () => {
    await join('dave');
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await assertSucceeds(getDoc(doc(db('dave'), 'clubs/c1/matches/m1')));
  });

  test('a match must say who started it, and that never changes', async () => {
    const ref = doc(db('bob'), 'clubs/c1/matches/m1');
    await assertFails(setDoc(ref, { ...live('bob'), createdBy: 'carol' }));
    const { createdBy, ...noCreator } = live('bob');
    await assertFails(setDoc(ref, noCreator));
    await setDoc(ref, live('bob'));
    await assertFails(setDoc(ref, { ...live('bob', 2), createdBy: 'carol' }));
    // Carol is handed it and carries on: Bob is still who started it.
    await handOver('bob', 'carol');
    await assertSucceeds(
      setDoc(doc(db('carol'), 'clubs/c1/matches/m1'), live('carol', 2, 'm1', 'bob')),
    );
    await assertFails(
      setDoc(doc(db('carol'), 'clubs/c1/matches/m1'), live('carol', 3, 'm1', 'carol')),
    );
  });

  test('taking a match over does not give the right to delete it', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await handOver('bob', 'carol');
    await assertFails(deleteDoc(doc(db('carol'), 'clubs/c1/matches/m1')));
    await assertSucceeds(deleteDoc(doc(db('bob'), 'clubs/c1/matches/m1')));
  });

  test('a scorer deletes their own match; the owner deletes any', async () => {
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m1'), live('bob'));
    await setDoc(doc(db('bob'), 'clubs/c1/matches/m2'), live('bob', 1, 'm2'));
    await assertFails(deleteDoc(doc(db('carol'), 'clubs/c1/matches/m1')));
    await assertSucceeds(deleteDoc(doc(db('bob'), 'clubs/c1/matches/m1')));
    await assertSucceeds(deleteDoc(doc(db('alice'), 'clubs/c1/matches/m2')));
  });
});

describe('transfer and delete', () => {
  beforeEach(async () => {
    await createClub();
    await join('bob');
    await join('carol');
  });

  const transfer = (from, to) => {
    const b = writeBatch(db(from));
    b.update(doc(db(from), 'clubs/c1'), { ownerUid: to });
    b.update(doc(db(from), `clubs/c1/members/${to}`), { role: 'owner' });
    b.update(doc(db(from), `clubs/c1/members/${from}`), { role: 'scorer' });
    return b.commit();
  };

  test('the owner hands the club to a member', async () => {
    await assertSucceeds(transfer('alice', 'bob'));
    const club = await getDoc(doc(db('bob'), 'clubs/c1'));
    if (club.data().ownerUid !== 'bob') throw new Error('expected bob');
    // Bob now runs it; Alice can't change roles any more.
    await assertSucceeds(promote2('bob', 'carol'));
    await assertFails(
      updateDoc(doc(db('alice'), 'clubs/c1/members/carol'), { role: 'viewer' }),
    );
  });

  const promote2 = (owner, uid) =>
    updateDoc(doc(db(owner), `clubs/c1/members/${uid}`), { role: 'scorer' });

  test('only the owner transfers, and only to a member', async () => {
    await assertFails(transfer('bob', 'carol'));
    const b = writeBatch(db('alice'));
    b.update(doc(db('alice'), 'clubs/c1'), { ownerUid: 'mallory' });
    await assertFails(b.commit());
  });

  test('nobody can make themselves owner', async () => {
    await assertFails(
      updateDoc(doc(db('bob'), 'clubs/c1/members/bob'), { role: 'owner' }),
    );
    await assertFails(updateDoc(doc(db('bob'), 'clubs/c1'), { ownerUid: 'bob' }));
  });

  test('only the owner deletes the club, membership going with it', async () => {
    await assertFails(deleteDoc(doc(db('bob'), 'clubs/c1')));
    // Owner empties it, then deletes their membership and the club together.
    await deleteDoc(doc(db('alice'), 'clubs/c1/members/bob'));
    await deleteDoc(doc(db('alice'), 'clubs/c1/members/carol'));
    // Not their own membership on its own (that would orphan the club).
    await assertFails(deleteDoc(doc(db('alice'), 'clubs/c1/members/alice')));
    const b = writeBatch(db('alice'));
    b.delete(doc(db('alice'), 'invites/ABC123'));
    b.delete(doc(db('alice'), 'clubs/c1/members/alice'));
    b.delete(doc(db('alice'), 'clubs/c1'));
    await assertSucceeds(b.commit());
  });
});

describe('presence', () => {
  beforeEach(async () => {
    await createClub();
    await join('bob');
  });

  const here = (role = 'viewing') => ({
    matchId: 'm1',
    role,
    name: 'x',
    at: serverTimestamp(),
  });

  test('members mark themselves watching or scoring, and see each other', async () => {
    await assertSucceeds(setDoc(doc(db('bob'), 'clubs/c1/presence/bob'), here()));
    await assertSucceeds(
      setDoc(doc(db('alice'), 'clubs/c1/presence/alice'), here('scoring')),
    );
    // Bob is a viewer: he can't claim to be scoring.
    await assertFails(setDoc(doc(db('bob'), 'clubs/c1/presence/bob'), here('scoring')));
    await assertSucceeds(getDocs(collection(db('bob'), 'clubs/c1/presence')));
    await assertSucceeds(deleteDoc(doc(db('bob'), 'clubs/c1/presence/bob')));
  });

  test('nobody writes someone else\'s presence; outsiders see nothing', async () => {
    await assertFails(setDoc(doc(db('bob'), 'clubs/c1/presence/alice'), here()));
    await assertFails(setDoc(doc(db('mallory'), 'clubs/c1/presence/mallory'), here()));
    await assertFails(getDocs(collection(db('mallory'), 'clubs/c1/presence')));
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/presence/bob'), { ...here(), role: 'owner' }),
    );
  });
});

describe('presence: no spoofing', () => {
  beforeEach(async () => {
    await createClub();
    await join('bob');
  });
  const ref = () => doc(db('bob'), 'clubs/c1/presence/bob');
  const base = { matchId: 'm1', role: 'viewing', name: 'Bob', at: serverTimestamp() };

  test('the time must be the server\'s', async () => {
    await assertFails(setDoc(ref(), { ...base, at: Timestamp.fromMillis(Date.now() + 864e8) }));
    await assertFails(setDoc(ref(), { ...base, at: 'forever' }));
    await assertSucceeds(setDoc(ref(), base));
  });

  test('names and match ids must be short strings', async () => {
    await assertFails(setDoc(ref(), { ...base, name: 123 }));
    await assertFails(setDoc(ref(), { ...base, name: 'x'.repeat(61) }));
    await assertFails(setDoc(ref(), { ...base, matchId: 5 }));
  });

  test('the owner can clear everyone\'s (deleting the club)', async () => {
    await setDoc(ref(), base);
    await assertSucceeds(deleteDoc(doc(db('alice'), 'clubs/c1/presence/bob')));
  });
});

describe('member profiles', () => {
  beforeEach(() => createClub());

  test('a joiner\'s name and email must be sensible strings', async () => {
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/members/bob'), {
        role: 'viewer', name: 123, email: '', inviteCode: 'ABC123',
      }),
    );
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/members/bob'), {
        role: 'viewer', name: 'x'.repeat(101), email: '', inviteCode: 'ABC123',
      }),
    );
    await assertSucceeds(join('bob'));
    await assertFails(updateDoc(doc(db('bob'), 'clubs/c1/members/bob'), { name: ['x'] }));
    await assertSucceeds(updateDoc(doc(db('bob'), 'clubs/c1/members/bob'), { name: 'Bobby' }));
  });
});

describe('match documents', () => {
  beforeEach(async () => {
    await createClub();
    await join('bob');
    await promote('bob');
  });
  const m = (extra = {}) => ({
    match: { id: 'm1' }, status: 'live', scorerUid: 'bob', createdBy: 'bob', version: 1, ...extra,
  });
  const ref = () => doc(db('bob'), 'clubs/c1/matches/m1');

  test('the match inside must be the document\'s match', async () => {
    await assertFails(setDoc(ref(), m({ match: { id: 'other' } })));
    await assertFails(setDoc(ref(), m({ match: 'x' })));
  });

  test('version must be a number and unknown fields are refused', async () => {
    await assertFails(setDoc(ref(), m({ version: 'x' })));
    await assertFails(setDoc(ref(), m({ junk: 1 })));
    await assertSucceeds(setDoc(ref(), m({ createdAt: 'a', updatedAt: 'b' })));
  });

  test('an update must keep the match id', async () => {
    await setDoc(ref(), m());
    await assertFails(setDoc(ref(), m({ version: 2, match: { id: 'm2' } })));
    await assertSucceeds(setDoc(ref(), m({ version: 2 })));
  });
});

describe('ownership transfer is all-or-nothing', () => {
  beforeEach(async () => {
    await createClub();
    await join('bob');
  });

  test('changing ownerUid alone is refused', async () => {
    await assertFails(updateDoc(doc(db('alice'), 'clubs/c1'), { ownerUid: 'bob' }));
  });

  test('team squads cannot list a player twice', async () => {
    await promote('bob');
    await assertFails(
      setDoc(doc(db('bob'), 'clubs/c1/teams/t1'), { name: 'T', playerIds: ['a', 'a'] }),
    );
    await assertSucceeds(
      setDoc(doc(db('bob'), 'clubs/c1/teams/t1'), { name: 'T', playerIds: ['a', 'b'] }),
    );
  });
});

describe('user documents', () => {
  test('only you can read or write your own', async () => {
    await assertSucceeds(setDoc(doc(db('bob'), 'users/bob'), { clubs: {} }));
    await assertFails(getDoc(doc(db('mallory'), 'users/bob')));
    await assertFails(setDoc(doc(db('mallory'), 'users/bob'), { clubs: {} }));
  });
});
