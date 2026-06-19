const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

initializeApp();
const db = getFirestore();

async function check() {
  const comms = await db.collection('communications').get();
  for (const doc of comms.docs) {
    const data = doc.data();
    if (data.sender_name && data.sender_name.includes('باطرف')) {
      console.log('Comm:', data.subject);
      console.log('  Sender:', data.sender_name);
      console.log('  Target ID:', data.target_id);
      console.log('  Current RCV:', data.current_rcv_id);
      console.log('  Target Role:', data.target_role);
      console.log('  Original RCV:', data.original_target_id);
    }
  }

  const users = await db.collection('users').get();
  for (const doc of users.docs) {
    const data = doc.data();
    if (data.full_name && data.full_name.includes('الكثيري')) {
       console.log('User:', data.full_name);
       console.log('  UID:', doc.id);
       console.log('  Title:', data.administrative_title);
       console.log('  Manager:', data.manager_id);
    }
    if (data.administrative_title === 'university_president') {
       console.log('President UID:', doc.id);
    }
  }
}
check();
