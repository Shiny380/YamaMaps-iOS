import SwiftUI

@MainActor
struct IntroductionDialogView: View {
    let isCompleting: Bool
    let onDone: () -> Void

    @State private var currentPage = 0

    private var primaryButtonTitle: String {
        isCompleting ? "Saving..." : resolveIntroductionPrimaryButtonLabel(currentPage: currentPage, pageCount: introductionPages.count)
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $currentPage) {
                ForEach(Array(introductionPages.enumerated()), id: \.offset) { index, page in
                    IntroductionPageView(page: page)
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                        .padding(.bottom, 12)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .allowsHitTesting(!isCompleting)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Welcome")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    IntroductionPageIndicatorsView(
                        currentPage: currentPage,
                        pageCount: introductionPages.count
                    )

                    HStack(spacing: 12) {
                        Button("Back") {
                            goBack()
                        }
                        .buttonStyle(.bordered)
                        .disabled(currentPage == 0 || isCompleting)

                        Spacer(minLength: 0)

                        Button(action: advanceOrComplete) {
                            if isCompleting {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(primaryButtonTitle)
                                }
                            } else {
                                Text(primaryButtonTitle)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isCompleting)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .background(.bar)
            }
        }
        .interactiveDismissDisabled(true)
    }

    private func goBack() {
        guard currentPage > 0 else {
            return
        }
        withAnimation(.easeInOut) {
            currentPage -= 1
        }
    }

    private func advanceOrComplete() {
        if isLastIntroductionPage(currentPage: currentPage, pageCount: introductionPages.count) {
            onDone()
            return
        }

        withAnimation(.easeInOut) {
            currentPage += 1
        }
    }
}

private struct IntroductionPageView: View {
    let page: IntroductionPageContent

    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(page.title)
                    .font(.title2.weight(.semibold))

                Text(page.description)
                    .font(.body)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(page.bullets, id: \.self) { bullet in
                        Text("• \(bullet)")
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let footerLinkPrefixText = page.footerLinkPrefixText,
                   let footerLinkText = page.footerLinkText,
                   let footerLinkURLString = page.footerLinkURLString,
                   let url = URL(string: resolveExternalURLString(footerLinkURLString)) {
                    Text(introductionFooterLinkText(prefix: footerLinkPrefixText, linkText: footerLinkText, url: url))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

private func introductionFooterLinkText(prefix: String, linkText: String, url: URL) -> AttributedString {
    var text = AttributedString(prefix)
    var link = AttributedString(linkText)
    link.link = url
    link.foregroundColor = .accentColor
    link.underlineStyle = .single
    text += link
    return text
}

private struct IntroductionPageIndicatorsView: View {
    let currentPage: Int
    let pageCount: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<pageCount, id: \.self) { pageIndex in
                Circle()
                    .fill(pageIndex == currentPage ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: pageIndex == currentPage ? 10 : 8, height: pageIndex == currentPage ? 10 : 8)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
