const { onDocumentDeleted } = require("firebase-functions/v2/firestore");
const { getStorage } = require("firebase-admin/storage");
const admin = require("firebase-admin");

admin.initializeApp();

// =====================================================
// دالة مساعدة: استخراج مسار الملف من رابط Firebase Storage
// =====================================================
function extractFilePathFromUrl(url) {
  if (!url || typeof url !== "string") return null;

  try {
    const decodedUrl = decodeURIComponent(url);
    const match = decodedUrl.match(/\/o\/(.+?)\?/);
    return match && match[1] ? match[1] : null;
  } catch (error) {
    console.error("خطأ في تحليل الرابط:", url, error);
    return null;
  }
}

// =====================================================
// دالة مساعدة: حذف ملف واحد من Storage بأمان
// =====================================================
async function deleteFileFromStorage(bucket, filePath) {
  try {
    const file = bucket.file(filePath);
    await file.delete();
    console.log(`✅ تم حذف الملف: ${filePath}`);
    return true;
  } catch (error) {
    // 404 = الملف غير موجود مسبقاً — ليس خطأ حقيقياً
    if (error.code === 404) {
      console.log(`⚠️ الملف غير موجود (محذوف مسبقاً): ${filePath}`);
    } else {
      console.error(`❌ خطأ في حذف الملف ${filePath}:`, error.message);
    }
    return false;
  }
}

// =====================================================
// الدالة الرئيسية: تنظيف الملفات اليتيمة (Garbage Collection)
// =====================================================
/**
 * دالة سحابية تعمل تلقائياً في سيرفرات جوجل (Backend)
 * عند حذف مستند من مجموعة "communications"
 *
 * تقوم بمسح جميع الملفات المرتبطة بالمراسلة:
 *  1. ملف الخطاب المُولّد (generated_docx_url)
 *  2. جميع المرفقات الإضافية (attachments[].url)
 */
exports.deleteAttachedFilesOnCommunicationDelete = onDocumentDeleted(
  "communications/{commId}",
  async (event) => {
    const deletedData = event.data.data();
    if (!deletedData) return null;

    const bucket = getStorage().bucket();
    const deletionPromises = [];

    // --- 1. حذف ملف الخطاب المُولّد (DOCX/PDF) ---
    const generatedDocxUrl = deletedData.generated_docx_url;
    if (generatedDocxUrl) {
      const filePath = extractFilePathFromUrl(generatedDocxUrl);
      if (filePath) {
        deletionPromises.push(deleteFileFromStorage(bucket, filePath));
      }
    }

    // --- 2. حذف جميع المرفقات الإضافية ---
    const attachments = deletedData.attachments;
    if (Array.isArray(attachments)) {
      for (const attachment of attachments) {
        const attachmentUrl = attachment.url || attachment.download_url;
        if (attachmentUrl) {
          const filePath = extractFilePathFromUrl(attachmentUrl);
          if (filePath) {
            deletionPromises.push(deleteFileFromStorage(bucket, filePath));
          }
        }
      }
    }

    // --- 3. التحقق من الحقول القديمة (للتوافقية) ---
    const legacyFields = ["pdf_url", "file_url", "attachment_url"];
    for (const field of legacyFields) {
      if (deletedData[field]) {
        const filePath = extractFilePathFromUrl(deletedData[field]);
        if (filePath) {
          deletionPromises.push(deleteFileFromStorage(bucket, filePath));
        }
      }
    }

    if (deletionPromises.length === 0) {
      console.log("لا توجد ملفات مرتبطة بهذه المراسلة. تم التخطي.");
      return null;
    }

    // تنفيذ جميع عمليات الحذف بالتوازي
    const results = await Promise.allSettled(deletionPromises);
    const succeeded = results.filter((r) => r.status === "fulfilled" && r.value === true).length;
    const total = results.length;

    console.log(`🗑️ تم حذف ${succeeded}/${total} ملف مرتبط بالمراسلة ${event.params.commId}`);
    return null;
  }
);

// =====================================================
// دالة: حذف حساب Auth عند حذف مستخدم من Firestore
// =====================================================
exports.deleteAuthUserOnFirestoreDelete = onDocumentDeleted("users/{userId}", async (event) => {
  const userId = event.params.userId;
  
  if (!userId) return;

  try {
    await admin.auth().deleteUser(userId);
    console.log(`✅ تم حذف حساب Firebase Auth للمستخدم: ${userId}`);
  } catch (error) {
    if (error.code === 'auth/user-not-found') {
      console.log(`ℹ️ حساب Firebase Auth غير موجود مسبقاً للمستخدم: ${userId}`);
    } else {
      console.error(`❌ خطأ أثناء حذف حساب Firebase Auth: ${userId}`, error);
    }
  }
});

// =====================================================
// دالة توليد الـ PDF باستخدام CloudConvert
// =====================================================
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const PizZip = require("pizzip");
const Docxtemplater = require("docxtemplater");
const CloudConvert = require("cloudconvert");
const CLOUDCONVERT_API_KEYS = [
  "eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJhdWQiOiIxIiwianRpIjoiMTAwYjRiNTgwOWY3OGViNGE4N2IzYWM2YmY4NTFiMjM1NDk3Y2VkNTFjZDk5YjQzOTE0YjQ3MmQ3Nzc1MTgzZjE1NGFjYTM0MWI5NzFhMjkiLCJpYXQiOjE3ODE4NDI3MjcuMzQ4NzY2LCJuYmYiOjE3ODE4NDI3MjcuMzQ4NzY3LCJleHAiOjQ5Mzc1MTYzMjcuMzQzNjM5LCJzdWIiOiI3NjAzMDQxNCIsInNjb3BlcyI6WyJ0YXNrLnJlYWQiLCJ0YXNrLndyaXRlIiwidXNlci53cml0ZSIsInVzZXIucmVhZCJdfQ.SoeSpe1NaNfEvs0LrHqeFuo-uRNPvl6W369_MWNWqUfp7AR4uFojdV2ZK1fiFlzg18j_Jl4U_ZtKwNuYshYNZdN-BAD-6LzvozmedJAJpKSA5JJLbVQpBWRH81IR4zPdbtBVocKCKJS5y-GX0bBkecVd3o6WsNfptS6Ln2IneWvLuQG4YSvKsrwYFuIcODNPrafqfMeOviz5lfraIUwQuhl2_ZTdtdARnwmkPx4P1aFW4EXrzvvWDr4lQwxDhFEoRAcPWmgX7skT1lKlgixPNpkShsiEPcAXg63LKXMjjcRI0czydZnh98BgcbZwDUQpWLG_fGk2QyDoY_4CjDHeBJfVLQ39CYwZrj2W6tKImgwv-fm63Eim0Ja8k8lY0EQoorHWko0USNYAB_IegelOZsT22XplHHEBVWdUFRezK8gfXvEDm1hUGw4xk92CqdbNjCCLqCSGL5isgL8APWXIA7hz7lmDiasYvXWeXUE7892akH3ZNZdm__MzYWGHUciUQSAIxy7_qUXYDdUyw0KVqs_WxefZqQJUFeJyhSeP7XBspi7zBupTTlpN0cXun_z3M7WXasOSUxyJz6TqwsA1HZYtWrnXMwOdjcOxupqs_kDHSHWKB97ovWpT3slPfj9Z_T6_XWmQZv2-j8SH4WX4nCOMjFRCIApmx7gpZYJrCkA",
  // يمكنك إضافة مفاتيح أخرى هنا بين علامتي تنصيص مع فاصلة.
  "eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJhdWQiOiIxIiwianRpIjoiN2I4YThhYTQ5NTkxMzE4MTExYmMzMDZhYWM2NjE5MzMzYzk2ZDdiN2Q0NTAxNGJjMGUxYjUxYWI2NjNiYzllY2E3MjI1NTQyOWEzMGUwNTUiLCJpYXQiOjE3ODE4NzY1NjUuMTQyMDgyLCJuYmYiOjE3ODE4NzY1NjUuMTQyMDgzLCJleHAiOjQ5Mzc1NTAxNjUuMTM2OTQ1LCJzdWIiOiI3NjAzNDU3OCIsInNjb3BlcyI6WyJ1c2VyLnJlYWQiLCJ1c2VyLndyaXRlIiwidGFzay5yZWFkIiwidGFzay53cml0ZSJdfQ.CSAygoxJkriGnb70mGSJLK6xkNqhmeHTV5FjqeX2LcYzSZOSMnZmyyreoKL8QBr-GXhsbiiaRzovP1vHrBHrUcTmcf-BE23AqTz1q_4Dl8qJ4e9VQcgnCXal-ImnNhMak9o5LoKHqoqiou5ncoLcaEcy1WL6N42N3TcR8o2epH238lsIkLzhBwRszMZ-lxNiZ4DcduDrzCHrC7SiNEt-F1A1_LmLYqhwa4KLHiQOdmVq3hq1I7bnKd1iUeaHv1pq-bQyIFwOncRZsyjSsE6sRv9A73nUyR7nyveaAElsCeihm6NK80UrN54RsbS_ufvTaDTMvP90rQMNu55MVugw3mD_rhKfsiZ1L0eGdij-VAjOYAfh1EAlYArw-wyJb8zaMKJ-p385Cd3loG6aCd2xf5VSBHENir-i9kvYVUQIQMxn8bVM_9Zn3QXVJGHNd4pukC2_ATHSECYIx3OjMDYliIUrgZYndPomfG_oaeD0M-M4n5fueITq9AiBKBLJ-97OnzdWoqNcpVXEVPmHnPU5X5SsfXobLtq0fALMy3fAOh7yXkn-YMamwtj2B53eJaWYo8E37offNP83A52ovFR8DK_637hX0Temub5j8CbyYD5EREmJr-MBotVWgKHQt-A2RVQn3tSNpNoYezmz2fHKI_rIbhgrea18BKZU0IiUdss",
  "eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJhdWQiOiIxIiwianRpIjoiZjE5Y2RkMmVmNTU1OWExNjRiNTViZGY0MTUwYTM5MzU1MGY0NjFjODQ3ZjZmYWVlMDZlZGZkN2VlZWQwNWU2NjQ0ZDJmNjBjOTZjMTBhMTIiLCJpYXQiOjE3ODE4NzY4NDYuODM0OTkzLCJuYmYiOjE3ODE4NzY4NDYuODM0OTk1LCJleHAiOjQ5Mzc1NTA0NDYuODI3ODY2LCJzdWIiOiI3NjAzNDc2OSIsInNjb3BlcyI6WyJ1c2VyLnJlYWQiLCJ1c2VyLndyaXRlIiwidGFzay5yZWFkIiwidGFzay53cml0ZSJdfQ.FJlnOEOqXpXFHvUuHWyCFE9bv6ytUCkaNTgrOrHQwgWWYRfhhbdhtRG0yYvfIMBgVIrUSCm8r8HLmHQ9E1vp7IC6QcUCoiaeBW6LmDsqAEcHIMhk54lPBSIavkNsAScmgvh3xLa-rFTb67ln5JjfcJWxSYZ1okX1zeaFZnjPbe_QXAwqj9kaDeHsVrK6sfswKeWpEgwmYtTpu203gH6oaOfIdMsYDH5gVnKuQ2PmesCkVWvcwmQqE14AWN1ezbY05q5mjsIjW6ENfZfXBCAfh6evBpQ8lVKLwSVkAZN4rM_T40f99MiyZ_r40oiSVsCivrSmFjA6PPfJPgEkdXGkbaEVK6Iq_MVOeYBrtV9Dq1MCdYfbFQl7kaIcxMmyvW5ib6vY9DjWQlv8-TJ38cm8r4ixCoOhqFBkFT6akSkMbCGkq3fAI6lCL9gWlXzDoUuxGVKSo6G24gr8AbwjPtfwY7-30iBVnCe_x12tGcUpsBGQqE1CVc104Ip_6AVzhI0FnYeofHQI8QodFvgd0wcPXrVBmbhZV1p0X1bcQvGYR8RznloJ71kWIhEWcOTtlSSvOTlg04TI1ziCTm2v2keW6OuB4XBuuTjMqY2WohPo8B4n3wzGJIEy9LyFZOWwr0ssTIjzIjGlPMPh1vhoqbmReOYoNTh_-aQ8A-XoR-g44_U",
  "eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJhdWQiOiIxIiwianRpIjoiMjdjOWUyMmVjNTgyZmQxMDBmYTcwMzExZWI2NDgyZGEyNzlmMjQ0NDBhMjkyYjk0M2YxMGY5N2QzM2ZiYjQxMzk2NmVlNGE1ZmE5NDdmODMiLCJpYXQiOjE3ODE4ODYyMTEuNTg2MTkyLCJuYmYiOjE3ODE4ODYyMTEuNTg2MTkzLCJleHAiOjQ5Mzc1NTk4MTEuNTgxMzczLCJzdWIiOiI3NjAzNjQyNSIsInNjb3BlcyI6WyJ1c2VyLnJlYWQiLCJ1c2VyLndyaXRlIiwidGFzay5yZWFkIiwidGFzay53cml0ZSJdfQ.NP5YU6uKQUAeieqJAONUUxEb_hAt_S0o6rTnyNkiOdNqlOF6RkbeaQBbDHIY48XQdlAAGd4W2lOtKrYCRsKC5l84hCZ2fEQrCDLYrJjBfwQcBSHZZe5--3CqnwcUugTbcyskF5EAjH64gIKGIUtrjFMbH_pHLIvlEnr2EUrZTvRt3JbghfWPqhqb2S0j2JIXbBmNHpT718pqRC8ZAo4-ldE7Q_0XWxdqDZmoLkDrRPdBYzgsnAYVsnI7mo2v-Cp5emeJG-YdzeP7dcPBI-OLh355P3wieuO4s2BgmgbBURSRYonIDcr-yVVzazj_nmGFYgYF97jd_bP7GeXXHlNeGboiBIx7BOYR9fq0-lLliiAoykyZoy0WieuCX_r4OUhPZjRh6WbhPjrlYscVn9lYcOcZZ_CLw9l4imMTd0SyDyYIbxgmocXkAcu42AuhJPvmCVVDfTvFjJ5eeCXQ2-YLv9-SvIOC_65JMqp8V6iarAn9Wrm_FBE1a-C8PFVJxVYWbqBSSrSTltx--ryQwCE7uKE7mdCO6Nf-3s_w2T2GuW3jww1Sc84vCXPKHPoSnpaESH3xuZ_srARONJMT8n_O_7kn0vcjsjfPbrp7-LKLGsjizCimwQSp06aDtHKSL0ZEYL5GIw6OPSKCIVsqw-FFoGmidwvaVCkYUI6zwEwx790",
  "eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJhdWQiOiIxIiwianRpIjoiNDUwOTkxMmZiYWQ3NjA0YjZlOWMxNDQyM2Q1YmRjNGQ3MzU1MTc3YjYzMDE3YWQzZTlkNzE5MmM2ODNlMzBlMTU2YTc3ZmY1YmIwODgxYjIiLCJpYXQiOjE3ODE4ODY2MjEuODYxMDkyLCJuYmYiOjE3ODE4ODY2MjEuODYxMDk0LCJleHAiOjQ5Mzc1NjAyMjEuODU1MjcyLCJzdWIiOiI3NjAzNjUxMCIsInNjb3BlcyI6WyJ1c2VyLnJlYWQiLCJ1c2VyLndyaXRlIiwidGFzay5yZWFkIiwidGFzay53cml0ZSJdfQ.Q9AH18wHEhL2y2o_9JA5Je7w606O3sP40hpvNWLryuEfMCMj3mASl-yqhNS0hU0nsebaEXAdWuYh03esbA_RpxDrVck80LBHhr5fweYAw_kNpYZ1KzyPp1VlPx-93n8Jm81NAHTU07xk4UcYVAoEkCAyPjyKuS0ncqoQM0sy-S5N5h9uoWWxls-PLdpdY9-rvZxSn9LzJyb9fZhm4zVzM8DdWZb7OIyEKEbe2H22KLSMEDAmoVAMLvkpks7TEX9ET4E6L7ey65mAFeHLN16DrIFqqPlhOpSaJs9XF7dbBWnuvzw6giw19jRy2wd6fysbtpqSRXi-axwdHEKqIOD7ABfNk6T2tfjfnUCEokAxw4XmTRkcm8DoK24TtDaiI--6-hQESkkTOGISaW2iisCrixx5Wu74vTd_Qw_IThesoI0vSqnXQTWg0teKLisJcQRBW6xiiqAptqx1SVlu3TgnNvdYAB3b0xTNzlcZXe6EWTTGJTaC_1A7a15WjB3RW0Wm_cXxOMupWuItC-ROpWxz3yjxD6AVhbvIFlKbJibWmaYXZpTW5PWzG9ncxGjdgsmt386O1rUdJfZM7gXW3cHGYwN6Uz4qKQm7vkYH0KfjJt5-WIIkLG7JhRMsGUA1IxvawsdyjoV1ZhXV8lCS3Xq-kmviJKROvlprLHfU98uL5BI",
  "eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJhdWQiOiIxIiwianRpIjoiYWExNzU2MDAyYWY3YTBlODg3MDMzYjQ5YTE0YmYwN2ExOWRkZTFhZDA4MzljMzRmYzg1ZWM3NTZhZTVkZjgyMjcwZjMyOTJjZjViODI4MzQiLCJpYXQiOjE3ODE4ODc1MDguOTczNjc1LCJuYmYiOjE3ODE4ODc1MDguOTczNjc2LCJleHAiOjQ5Mzc1NjExMDguOTY2NzQ2LCJzdWIiOiI3NjAzNjY0MSIsInNjb3BlcyI6WyJ1c2VyLnJlYWQiLCJ1c2VyLndyaXRlIiwidGFzay5yZWFkIiwidGFzay53cml0ZSJdfQ.Fz0Gflw3oTItcMT6i7wV0zDQmz78KfJI8MQehYxSPYlWObkSBZeuFAflQdr1Kqz-Lyy087LkveVQrbJf7qg5sbx2DiaRdi9PuMh-8VhL-uHAV1e300DnhN43Gq1PFLWJATkOonxNNmPfMt2gUmRy6vpqWLw2QC1nKrnZmtPxpbG8tUG4syqvqkYomkdhkE5U6X4dV4wRHemPgP-_LYlaHq3CNN1kt0wR1vffTee45Kdr7z5G6w2Du8q7VLNTNNOWwzBA_lymgvvarcRK0X2L8cqYpM06qi43yn-oOqvMqnXEEp3W6dE3TjHXMrSndFo68Iede_75z1W2-YyI3rLl9-KQ-sbrxefWVZvWTMpeQ3kVX8Wv6OWC7AnaFzjj0eaiq8MhNc6YypHSJt_6a5nM6SbxHRjTism4h4nvwJmgR9ZNU7gZVJrLpdSdowu52lNkSXkySSl9xuZNFkLCI1DiMfP_j3i0qadKI6ZquDs1idLVJ6dRrUZPIxfAnxPI4t66fIF2pOPyV_qukY0McohgPKQ7zXK2equ9Et-aJt7Dujx-KHv8bO3QuMD1B53Uvq3WRMZam6JhuVgzFE8psafOT1TGd5g5J5j_QcCCZpFEcVczx88TCMUZ1f7iO9G-x-RWormTnePhOjSlz8nPmqrGn4FJk6yCSfbMcPnc5vi1TzI",
];
const fetch = require("node-fetch"); // node-fetch v2 is needed, but we can use native fetch in Node 18+

exports.generateCorrespondencePDF = onCall(async (request) => {
  // التحقق من الصلاحيات
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "يجب تسجيل الدخول لتنفيذ هذه العملية.");
  }

  const data = request.data;
  const { templateUrl, docData, commId } = data;

  if (!templateUrl || !docData) {
    throw new HttpsError("invalid-argument", "البيانات ناقصة: يجب توفير رابط القالب وبيانات المخاطبة.");
  }

  try {
    // 1. تحميل القالب من الرابط (Download template docx)
    const response = await globalThis.fetch(templateUrl);
    if (!response.ok) {
      throw new Error(`فشل في تحميل القالب: ${response.statusText}`);
    }
    const arrayBuffer = await response.arrayBuffer();
    const buffer = Buffer.from(arrayBuffer);

    // 2. حقن البيانات باستخدام Docxtemplater
    const ImageModule = require("docxtemplater-image-module-free");
    const QRCode = require("qrcode");
    
    // إنشاء الباركود
    const finalHash = docData.digital_signature || `legacy_${commId}`;
    const verifyUrl = `https://seiyun-university-system.web.app/#/verify?id=${commId}&hash=${finalHash}`;
    const qrCodeDataUrl = await QRCode.toDataURL(verifyUrl, { width: 100, margin: 1 });

    // تحميل الصور مسبقاً لتجنب مشاكل Promises في Docxtemplater
    const preloadedImages = {};
    
    // تحميل التوقيع
    if (docData.sender_signature_url) {
      try {
        const res = await globalThis.fetch(docData.sender_signature_url);
        if (res.ok) preloadedImages.Signature = Buffer.from(await res.arrayBuffer());
      } catch (e) { console.error("Failed to load signature"); }
    }
    
    // تحميل الختم
    if (docData.sender_seal_url) {
      try {
        const res = await globalThis.fetch(docData.sender_seal_url);
        if (res.ok) preloadedImages.Seal = Buffer.from(await res.arrayBuffer());
      } catch (e) { console.error("Failed to load seal"); }
    }
    
    // تحويل الباركود
    preloadedImages.QrCode = Buffer.from(qrCodeDataUrl.replace(/^data:image\/\w+;base64,/, ""), "base64");

    const emptyImageBuffer = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=", "base64");

    const opts = {};
    opts.centered = false;
    opts.getImage = function(tagValue, tagName) {
        if (preloadedImages[tagName]) {
            return preloadedImages[tagName];
        }
        return emptyImageBuffer;
    };
    opts.getSize = function(img, tagValue, tagName) {
        if (!preloadedImages[tagName]) return [1, 1]; // إخفاء المساحة
        if (tagName === "QrCode") return [75, 75];
        if (tagName === "Seal") return [100, 100];
        return [150, 80];
    };
    const imageModule = new ImageModule(opts);

    const zip = new PizZip(buffer);
    const doc = new Docxtemplater(zip, {
      paragraphLoop: true,
      linebreaks: true,
      modules: [imageModule],
    });

    // استخراج مكان الجدول من النص
    const bodyText = docData.body || "";
    const tablePlaceholder = "[الجدول]";
    let bodyTop = bodyText;
    let bodyBottom = "";

    if (bodyText.includes(tablePlaceholder)) {
      const parts = bodyText.split(tablePlaceholder);
      bodyTop = parts[0].trim();
      bodyBottom = parts.slice(1).join(tablePlaceholder).trim(); // في حال كتبها أكثر من مرة بالخطأ ندمج الباقي
    }

    // تجهيز البيانات
    const templateVariables = {
      Ref: docData.ref_number || "",
      Date: docData.date || "",
      Subject: docData.subject || "",
      Body: bodyText, // كخيار احتياطي إذا كان القالب القديم لا زال مستخدماً
      BodyTop: bodyTop,
      BodyBottom: bodyBottom,
      Recipient: docData.recipient || "",
      SenderName: docData.sender_name || "",
      SenderRole: docData.sender_role || "",
      Signature: docData.sender_signature_url || "",
      Seal: docData.sender_seal_url || "",
      QrCode: qrCodeDataUrl,
    };

    // دعم إدراج جدول ديناميكي إذا كان tableData موجوداً عبر حقن Raw XML
    if (docData.tableData && Array.isArray(docData.tableData) && docData.tableData.length > 0) {
      let tableXml = `<w:tbl>
        <w:tblPr>
          <w:tblStyle w:val="TableGrid"/>
          <w:tblW w:w="0" w:type="auto"/>
          <w:tblBorders>
            <w:top w:val="single" w:sz="4" w:space="0" w:color="000000"/>
            <w:left w:val="single" w:sz="4" w:space="0" w:color="000000"/>
            <w:bottom w:val="single" w:sz="4" w:space="0" w:color="000000"/>
            <w:right w:val="single" w:sz="4" w:space="0" w:color="000000"/>
            <w:insideH w:val="single" w:sz="4" w:space="0" w:color="000000"/>
            <w:insideV w:val="single" w:sz="4" w:space="0" w:color="000000"/>
          </w:tblBorders>
          <w:jc w:val="center"/>
        </w:tblPr>`;
      
      for (const row of docData.tableData) {
        tableXml += `<w:tr>`;
        for (const cell of row) {
          tableXml += `
          <w:tc>
            <w:tcPr>
              <w:tcW w:w="0" w:type="auto"/>
              <w:vAlign w:val="center"/>
            </w:tcPr>
            <w:p>
              <w:pPr><w:jc w:val="center"/></w:pPr>
              <w:r><w:t>${(cell || "").replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')}</w:t></w:r>
            </w:p>
          </w:tc>`;
        }
        tableXml += `</w:tr>`;
      }
      tableXml += `</w:tbl>`;
      templateVariables.Table = tableXml;
    } else {
      templateVariables.Table = ""; // سيتم حذف الجدول إذا كان فارغاً
    }

    try {
      doc.render(templateVariables);
    } catch (error) {
      if (error.properties && error.properties.errors instanceof Array) {
        const errorMessages = error.properties.errors.map(e => e.properties && e.properties.explanation ? e.properties.explanation : (e.message || e.name)).join(" | ");
        console.error("Docxtemplater Error:", errorMessages);
        throw new Error(`خطأ في الأقواس داخل قالب الوورد: ${errorMessages}`);
      }
      throw error;
    }

    // الحصول على الملف المحقون كـ Buffer
    const renderedBuffer = doc.getZip().generate({
      type: "nodebuffer",
      compression: "DEFLATE",
    });

    const base64File = renderedBuffer.toString("base64");

    // 3. إرسال الملف إلى CloudConvert للتحويل إلى PDF (مع نظام التدوير الآلي للمفاتيح)
    let pdfUrl = null;
    let lastCloudConvertError = null;

    for (let i = 0; i < CLOUDCONVERT_API_KEYS.length; i++) {
      try {
        const cloudConvert = new CloudConvert(CLOUDCONVERT_API_KEYS[i]);
        
        let job = await cloudConvert.jobs.create({
          tasks: {
            "import-it": {
              operation: "import/base64",
              file: base64File,
              filename: "document.docx",
            },
            "convert-it": {
              operation: "convert",
              input: "import-it",
              input_format: "docx",
              output_format: "pdf",
              engine: "office", // يضمن تطابقاً تاماً مع MS Word
            },
            "export-it": {
              operation: "export/url",
              input: "convert-it",
            },
          },
        });

        // انتظار اكتمال الوظيفة
        job = await cloudConvert.jobs.wait(job.id);

        // التحقق من نجاح التحويل
        const exportTask = job.tasks.find(
          (task) => task.name === "export-it" && task.status === "finished"
        );

        if (!exportTask || !exportTask.result || !exportTask.result.files || exportTask.result.files.length === 0) {
          throw new Error("فشلت عملية التصدير في CloudConvert.");
        }

        const fileResult = exportTask.result.files[0];
        pdfUrl = fileResult.url; // رابط مؤقت للـ PDF من CloudConvert
        break; // نجحت العملية، اخرج من الحلقة!
      } catch (err) {
        lastCloudConvertError = err;
        console.warn(`فشل المفتاح رقم ${i + 1} في CloudConvert:`, err.message);
        // إذا فشل (مثلاً بسبب انتهاء الرصيد)، استمر للحلقة التالية لتجربة المفتاح الذي بعده
        continue;
      }
    }

    if (!pdfUrl) {
      throw new Error(`انتهى الرصيد المجاني في جميع مفاتيح التحويل السحابي أو حدث خطأ. آخر خطأ: ${lastCloudConvertError?.message}`);
    }

    // 4. تحميل الـ PDF ورفعه إلى Firebase Storage
    const pdfResponse = await globalThis.fetch(pdfUrl);
    if (!pdfResponse.ok) {
      throw new Error(`فشل في تحميل الـ PDF المولد: ${pdfResponse.statusText}`);
    }
    const pdfArrayBuffer = await pdfResponse.arrayBuffer();
    const pdfBuffer = Buffer.from(pdfArrayBuffer);

    const bucket = getStorage().bucket();
    const destinationPath = `communications/pdf/${commId}_${Date.now()}.pdf`;
    const file = bucket.file(destinationPath);
    
    await file.save(pdfBuffer, {
      metadata: {
        contentType: "application/pdf",
      },
    });

    // جعل الملف متاحاً عبر الرابط
    await file.makePublic();
    const finalPdfUrl = `https://storage.googleapis.com/${bucket.name}/${destinationPath}`;

    return {
      success: true,
      pdfUrl: finalPdfUrl,
    };
  } catch (error) {
    console.error("Error in generateCorrespondencePDF:", error);
    throw new HttpsError("internal", error.message || "حدث خطأ غير متوقع.");
  }
});
