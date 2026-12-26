// Moves contact details out of documents every signed-in user can read.
//   pets/{id}:   phone -> pets/{id}/private/contact; email, addedBy, ipAddress removed
//   users/{uid}: email, phoneNumber, location -> users/{uid}/private/contact
//
// Dry run:  node tool/migrate-contact.mjs
// Write:    node tool/migrate-contact.mjs --apply
// Needs GOOGLE_APPLICATION_CREDENTIALS. Safe to run again.
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getFirestore, FieldValue } from 'firebase-admin/firestore';

const apply = process.argv.includes('--apply');
initializeApp({ credential: applicationDefault() });
const db = getFirestore();

const PLAN = [
  { collection: 'pets', move: ['phone'], drop: ['email', 'addedBy', 'ipAddress'] },
  { collection: 'users', move: ['email', 'phoneNumber', 'location'], drop: ['ip'] },
];

for (const { collection, move, drop } of PLAN) {
  let count = 0;
  for (const doc of (await db.collection(collection).get()).docs) {
    const data = doc.data();
    const present = [...move, ...drop].filter((key) => key in data);
    if (present.length === 0) continue;
    count++;
    if (!apply) continue;

    const contactRef = doc.ref.collection('private').doc('contact');
    const saved = (await contactRef.get()).data() ?? {};
    // A value the owner already saved privately is newer than the old copy.
    const moved = Object.fromEntries(
      move.filter((key) => key in data && !(key in saved)).map((key) => [key, data[key]]),
    );
    const batch = db.batch();
    if (Object.keys(moved).length > 0) batch.set(contactRef, moved, { merge: true });
    batch.update(doc.ref, Object.fromEntries(present.map((key) => [key, FieldValue.delete()])));
    await batch.commit();
  }
  console.log(`${collection}: ${count} document(s) ${apply ? 'cleaned' : 'would be cleaned'}`);
}
