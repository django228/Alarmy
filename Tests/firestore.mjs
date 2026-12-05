import { readFile } from "node:fs/promises";
import { initializeTestEnvironment, assertFails, assertSucceeds } from "@firebase/rules-unit-testing";
import { doc, setDoc, getDoc, deleteDoc, getDocs, collection } from "firebase/firestore";

const env = await initializeTestEnvironment({
  projectId: "demo-alarmy",
  firestore: { rules: await readFile("firestore.rules", "utf8") }
});
try {
  const alice = env.authenticatedContext("alice").firestore();
  const bob = env.authenticatedContext("bob").firestore();
  const profile = db => doc(db, "profiles/alice");
  const grant = (db, from, to) => doc(db, "profiles", from, "allowed", to);
  const summary = { name: "Alice", days: [{ day: "2026-01-10", status: "Есть движение" }] };
  await assertSucceeds(setDoc(profile(alice), summary));
  await assertFails(getDoc(profile(env.unauthenticatedContext().firestore())));
  await assertFails(setDoc(profile(bob), summary));
  await assertFails(getDoc(profile(bob)));
  await assertSucceeds(setDoc(grant(alice, "alice", "bob"), { ok: true }));
  await assertFails(getDoc(profile(bob)));
  await assertFails(setDoc(grant(alice, "bob", "alice"), { ok: true }));
  await assertSucceeds(setDoc(grant(bob, "bob", "alice"), { ok: true }));
  await assertSucceeds(getDoc(profile(bob)));
  await assertFails(getDocs(collection(bob, "profiles")));
  await assertSucceeds(deleteDoc(grant(alice, "alice", "bob")));
  await assertFails(getDoc(profile(bob)));
} finally {
  await env.cleanup();
}
