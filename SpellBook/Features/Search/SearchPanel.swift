import SwiftUI

/// The title and Keep stay above the scrolling part of the panel.
struct SearchPanel<Results: View>: View {
    let model: SearchModel
    @ViewBuilder let results: () -> Results

    var body: some View {
        let corners = RoundedRectangle(cornerRadius: 36, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(model.selections.map(\.name).joined(separator: ", "))
                    .font(.title2.weight(.light))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                SearchKeepButton(model: model)
            }
            .padding(.leading, 20).padding(.trailing, 14).padding(.vertical, 12)
            results()
        }
        .background(SearchSheetGlass(panel: true))
        .clipShape(corners)
    }
}
