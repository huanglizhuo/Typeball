// JNI for com.clothpath.typeball.data.RimeNative. Strings cross as UTF-8 byte arrays,
// never as modified UTF-8 (NewStringUTF), so characters outside the BMP survive.
#include <jni.h>
#include <rime_api.h>

#include <cstring>
#include <string>

#define JNI(type, name) \
  extern "C" JNIEXPORT type JNICALL Java_com_clothpath_typeball_data_RimeNative_##name

namespace {

RimeApi* api() { return rime_get_api(); }

std::string str(JNIEnv* env, jbyteArray bytes) {
  std::string s(env->GetArrayLength(bytes), '\0');
  env->GetByteArrayRegion(bytes, 0, s.size(), reinterpret_cast<jbyte*>(&s[0]));
  return s;
}

jbyteArray bytes(JNIEnv* env, const char* s) {
  if (!s) s = "";
  jsize n = static_cast<jsize>(std::strlen(s));
  jbyteArray out = env->NewByteArray(n);
  if (out) env->SetByteArrayRegion(out, 0, n, reinterpret_cast<const jbyte*>(s));
  return out;
}

}  // namespace

JNI(void, nativeInitialize)(JNIEnv* env, jobject, jbyteArray shared, jbyteArray user) {
  const std::string data = str(env, shared), home = str(env, user);
  const std::string prebuilt = data + "/build", staging = home + "/build";
  RIME_STRUCT(RimeTraits, traits);
  traits.shared_data_dir = data.c_str();
  traits.prebuilt_data_dir = prebuilt.c_str();
  traits.user_data_dir = home.c_str();
  traits.staging_dir = staging.c_str();
  traits.distribution_name = "ClothType";
  traits.distribution_code_name = "clothtype";
  traits.distribution_version = "1";
  traits.app_name = "rime.clothtype";
  traits.log_dir = "";
  traits.min_log_level = 2;
  api()->setup(&traits);
  api()->initialize(&traits);
}

JNI(jlong, createSession)(JNIEnv*, jobject) {
  return static_cast<jlong>(api()->create_session());
}

JNI(jboolean, nativeSelectSchema)(JNIEnv* env, jobject, jlong session, jbyteArray schema) {
  return api()->select_schema(session, str(env, schema).c_str()) != 0;
}

JNI(jboolean, processKey)(JNIEnv*, jobject, jlong session, jint keycode) {
  return api()->process_key(session, keycode, 0) != 0;
}

JNI(jbyteArray, nativeGetInput)(JNIEnv* env, jobject, jlong session) {
  return bytes(env, api()->get_input(session));
}

JNI(jboolean, nativeSetInput)(JNIEnv* env, jobject, jlong session, jbyteArray input) {
  return api()->set_input(session, str(env, input).c_str()) != 0;
}

JNI(jboolean, selectCandidate)(JNIEnv*, jobject, jlong session, jint index) {
  return index >= 0 && api()->select_candidate(session, index) != 0;
}

JNI(jboolean, commitComposition)(JNIEnv*, jobject, jlong session) {
  return api()->commit_composition(session) != 0;
}

JNI(void, clearComposition)(JNIEnv*, jobject, jlong session) {
  api()->clear_composition(session);
}

JNI(jbyteArray, nativeGetCommit)(JNIEnv* env, jobject, jlong session) {
  RIME_STRUCT(RimeCommit, commit);
  if (!api()->get_commit(session, &commit)) return nullptr;
  jbyteArray text = commit.text ? bytes(env, commit.text) : nullptr;
  api()->free_commit(&commit);
  return text;
}

// [preedit, candidate 0, candidate 1, ...], or null without a context.
JNI(jobjectArray, nativeGetContext)(JNIEnv* env, jobject, jlong session) {
  RIME_STRUCT(RimeContext, context);
  if (!api()->get_context(session, &context)) return nullptr;
  const int count = context.menu.num_candidates;
  jobjectArray out = env->NewObjectArray(count + 1, env->FindClass("[B"), nullptr);
  for (int i = 0; out && i <= count; ++i) {
    jbyteArray item = bytes(env, i == 0 ? context.composition.preedit
                                        : context.menu.candidates[i - 1].text);
    env->SetObjectArrayElement(out, i, item);
    env->DeleteLocalRef(item);
  }
  api()->free_context(&context);
  return out;
}
