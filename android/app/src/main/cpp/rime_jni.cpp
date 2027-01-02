// JNI for com.clothpath.typeball.data.RimeNative. Strings cross as UTF-8 byte arrays,
// never as modified UTF-8 (NewStringUTF), so characters outside the BMP survive.
#include <jni.h>
#include <rime_api.h>

#include <cstring>
#include <string>
#include <vector>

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
  traits.distribution_name = "Typeball";
  traits.distribution_code_name = "typeball";
  traits.distribution_version = "1";
  traits.app_name = "rime.typeball";
  traits.log_dir = "";
  traits.min_log_level = 2;
  // Leaving traits.modules null lets librime load kDefaultModules. With BUILD_MERGED_PLUGINS=ON
  // and plugins/octagram present, librime's setup.cc appends "octagram" to kDefaultModules and
  // rime_api.cc calls rime_require_module_octagram() inside rime_declare_module_dependencies()
  // during setup(); initialize() then loads the "octagram" module group ("grammar"), registering
  // OctagramComponent. Whole-archive linking preserves the static module initializers.
  api()->setup(&traits);
  api()->initialize(&traits);
}

JNI(jlong, createSession)(JNIEnv*, jobject) {
  return static_cast<jlong>(api()->create_session());
}

JNI(jboolean, nativeSelectSchema)(JNIEnv* env, jobject, jlong session, jbyteArray schema) {
  const std::string id = str(env, schema);
  if (!api()->select_schema(session, id.c_str())) return false;
  // select_schema succeeds even for a schema that does not exist, so read it back.
  RimeConfig config = {nullptr};
  if (!api()->schema_open(id.c_str(), &config)) return false;
  const bool loaded = api()->config_get_cstring(&config, "schema/schema_id") != nullptr;
  api()->config_close(&config);
  return loaded;
}

JNI(void, cleanupAllSessions)(JNIEnv*, jobject) {
  api()->cleanup_all_sessions();
}

JNI(jobjectArray, nativeGetCandidates)(JNIEnv* env, jobject, jlong session, jint from, jint limit) {
  std::vector<std::string> found;
  RimeCandidateListIterator it = {nullptr};
  if (from >= 0 && api()->candidate_list_from_index(session, &it, from)) {
    while (static_cast<jint>(found.size()) < limit && api()->candidate_list_next(&it))
      found.emplace_back(it.candidate.text);
    api()->candidate_list_end(&it);
  }
  jobjectArray out = env->NewObjectArray(found.size(), env->FindClass("[B"), nullptr);
  for (size_t i = 0; out && i < found.size(); ++i) {
    jbyteArray item = bytes(env, found[i].c_str());
    env->SetObjectArrayElement(out, i, item);
    env->DeleteLocalRef(item);
  }
  return out;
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

JNI(void, nativeSetOption)(JNIEnv* env, jobject, jlong session, jbyteArray option, jboolean value) {
  api()->set_option(session, str(env, option).c_str(), value != 0);
}

JNI(jboolean, nativeGetOption)(JNIEnv* env, jobject, jlong session, jbyteArray option) {
  return api()->get_option(session, str(env, option).c_str()) != 0;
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

// commit_text_preview with candidate `index` highlighted, or null.
JNI(jbyteArray, nativeCommitPreview)(JNIEnv* env, jobject, jlong session, jint index) {
  if (index < 0) return nullptr;
  api()->highlight_candidate(session, index);  // False when it already is.
  RIME_STRUCT(RimeContext, context);
  if (!api()->get_context(session, &context)) return nullptr;
  jbyteArray text = context.commit_text_preview ? bytes(env, context.commit_text_preview) : nullptr;
  api()->free_context(&context);
  return text;
}

// [preedit, comment, candidate 0, candidate 1, ...]: the comment is the first candidate's, empty
// without one. Null without a context.
JNI(jobjectArray, nativeGetContext)(JNIEnv* env, jobject, jlong session) {
  RIME_STRUCT(RimeContext, context);
  if (!api()->get_context(session, &context)) return nullptr;
  const int count = context.menu.num_candidates;
  jobjectArray out = env->NewObjectArray(count + 2, env->FindClass("[B"), nullptr);
  const char* items[] = {context.composition.preedit, count > 0 ? context.menu.candidates[0].comment : nullptr};
  for (int i = 0; out && i < count + 2; ++i) {
    jbyteArray item = bytes(env, i < 2 ? items[i] : context.menu.candidates[i - 2].text);
    env->SetObjectArrayElement(out, i, item);
    env->DeleteLocalRef(item);
  }
  api()->free_context(&context);
  return out;
}
