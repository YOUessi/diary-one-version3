/// Build-time boundary for an offline frontend review installation.
/// It never deletes profiles/jobs or changes persisted pipeline preferences.
enum FrontendReviewBuild {
    static var allowsInternalCloudTools: Bool {
        #if NEXLEAP_FRONTEND_REVIEW
        false
        #else
        true
        #endif
    }
}
