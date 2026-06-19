const admin = require('firebase-admin');
const serviceAccount = require('./serviceAccountKey.json');

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount)
});

const db = admin.firestore();

async function run() {
  const users = await db.collection('users').get();
  console.log('--- USERS ---');
  users.forEach(doc => {
    console.log(doc.id, doc.data().full_name, doc.data().administrative_title, doc.data().email, doc.data().manager_id);
  });

  const allowed = await db.collection('allowed_users').get();
  console.log('--- ALLOWED USERS ---');
  allowed.forEach(doc => {
    console.log(doc.id, doc.data().full_name, doc.data().administrative_title);
  });

  const delegations = await db.collection('delegations').get();
  console.log('--- DELEGATIONS ---');
  delegations.forEach(doc => {
    console.log(doc.id, doc.data());
  });
}

run();
