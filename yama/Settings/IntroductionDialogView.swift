import SwiftUI

@MainActor
struct IntroductionDialogView: View {
    let isCompleting: Bool
    let onDone: () -> Void

    private enum Layout {
        static let maxWidth: CGFloat = 560
        static let maxHeight: CGFloat = 550
        static let pageHorizontalPadding: CGFloat = 24
        static let outerPadding: CGFloat = 24
    }

    @State private var currentPage = 0

    private var primaryButtonTitle: String {
        isCompleting ? "Saving..." : resolveIntroductionPrimaryButtonLabel(currentPage: currentPage, pageCount: introductionPages.count)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer(minLength: 0)

                    VStack(spacing: 0) {
                        Spacer()
                            .frame(height: 16)

                        TabView(selection: $currentPage) {
                            ForEach(Array(introductionPages.enumerated()), id: \.offset) { index, page in
                                IntroductionPageView(page: page)
                                    .padding(.horizontal, Layout.pageHorizontalPadding)
                                    .tag(index)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(!isCompleting)

                        Spacer()
                            .frame(height: 16)

                        Divider()

                        HStack(alignment: .center) {
                            Button("Back") {
                                goBack()
                            }
                            .disabled(currentPage == 0 || isCompleting)

                            Spacer(minLength: 16)

                            IntroductionPageIndicatorsView(
                                currentPage: currentPage,
                                pageCount: introductionPages.count
                            )

                            Spacer(minLength: 16)

                            Button(primaryButtonTitle) {
                                advanceOrComplete()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isCompleting)
                        }
                        .padding(.horizontal, Layout.pageHorizontalPadding)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                    }
                    .frame(maxWidth: Layout.maxWidth)
                    .frame(height: dialogHeight(for: geometry))
                    .background(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemBackground))
                            .shadow(color: .black.opacity(0.18), radius: 18, y: 10)
                    )

                    Spacer(minLength: 0)
                }
                .padding(Layout.outerPadding)
            }
        }
        .interactiveDismissDisabled(true)
    }

    private func dialogHeight(for geometry: GeometryProxy) -> CGFloat {
        min(Layout.maxHeight, geometry.size.height * 0.9)
    }

    private func goBack() {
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
        VStack(alignment: .leading, spacing: 32) {
            Text(page.title)
                .font(.title3.weight(.semibold))

            Text(page.description)
                .font(.body)
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(page.bullets, id: \.self) { bullet in
                        Text("• \(bullet)")
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if let footerLinkText = page.footerLinkText,
               let footerLinkURLString = page.footerLinkURLString,
               let url = URL(string: resolveExternalURLString(footerLinkURLString)) {
                Button {
                    openURL(url)
                } label: {
                    Text(footerLinkText)
                        .font(.body)
                        .foregroundStyle(Color.accentColor)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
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
