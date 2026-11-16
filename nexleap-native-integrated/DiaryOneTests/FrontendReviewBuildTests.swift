import Testing
@testable import DiaryOneInternal

struct FrontendReviewBuildTests {
    @Test func reviewBuildDoesNotEnableCloudRecoveryOrHiddenCloudTools() {
        #if NEXLEAP_FRONTEND_REVIEW
        #expect(!FrontendReviewBuild.allowsInternalCloudTools)
        #else
        #expect(FrontendReviewBuild.allowsInternalCloudTools)
        #endif
    }
}
