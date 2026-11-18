import SwiftUI
import WTCore

enum CommunityGuidelines {
    static let acceptedKey = "opentrace.guidelinesAccepted"
}

/// Uploads straight away once the community guidelines are accepted; the first time it asks first.
private struct UploadConfirmation: ViewModifier {
    @Binding var request: Itinerary?
    var chinese: Bool
    var onUpload: (Itinerary) -> Void
    @AppStorage(CommunityGuidelines.acceptedKey) private var accepted = false

    func body(content: Content) -> some View {
        content
            .onChange(of: request?.id) { _, id in
                guard id != nil, accepted, let plan = request else { return }
                request = nil
                onUpload(plan)
            }
            .alert(
                chinese ? zh("上傳到社群？") : "Upload to community?",
                isPresented: Binding(get: { request != nil && !accepted }, set: { if !$0 { request = nil } }),
                presenting: request
            ) { plan in
                Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
                Button(chinese ? zh("同意並上傳") : "Agree and upload") {
                    accepted = true
                    request = nil
                    onUpload(plan)
                }
            } message: { _ in
                Text(chinese
                    ? zh("所有人都會在主頁看到這條路線。請保持友善，不要加入個人資料、電話或連結。需要檢查的路線會先進入審核。")
                    : "Everyone on OpenTrace will see this route on Home. Keep it friendly, with no personal details, phone numbers or links. Routes that need a check go to review first.")
            }
    }
}

extension View {
    func uploadConfirmation(_ request: Binding<Itinerary?>, chinese: Bool, onUpload: @escaping (Itinerary) -> Void) -> some View {
        modifier(UploadConfirmation(request: request, chinese: chinese, onUpload: onUpload))
    }
}

/// Dark banner with the result of an upload.
struct UploadToast: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.white)
        .padding(14)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

extension ContentStore.UploadOutcome {
    func message(chinese: Bool) -> String {
        switch self {
        case .live:
            chinese ? zh("已上傳，其他人現在可以在主頁看到。") : "Uploaded. It's live on Home for everyone."
        case .review:
            chinese ? zh("已上傳，審核後會在主頁顯示。") : "Uploaded. It shows on Home once it's been reviewed."
        case .failed(let text):
            text
        }
    }
}
