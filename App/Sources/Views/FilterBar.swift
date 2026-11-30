import MaintenanceCore
import SwiftUI

/// The filter (F6): text for repository and package, and pickers for type, CI status and origin.
struct FilterBar<Focus: Hashable>: View {
    let controller: AppController
    var focus: FocusState<Focus?>.Binding
    let filterFocus: Focus

    private var strings: Strings { controller.strings }
    private var filter: ListFilter { controller.model.filter }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField(text: binding(\.text), prompt: Text(verbatim: strings(.filterText))) {
                    Text(verbatim: strings(.filterText))
                }
                .textFieldStyle(.roundedBorder)
                .focused(focus, equals: filterFocus)
                Button {
                    controller.setFilter(.none)
                } label: {
                    Text(verbatim: strings(.filterClear))
                }
                .fixedSize()
                .disabled(filter.isEmpty)
            }
            HStack(spacing: 6) {
                menu(strings(.filterType), UpdateType.allCases, \.updateTypes) { strings($0.key) }
                menu(strings(.filterCi), CIStatus.allCases, \.ciStatuses) { strings($0.key) }
                menu(strings(.filterOrigin), Origin.allCases, \.origins) { strings($0.key) }
                Spacer(minLength: 0)
                Toggle(isOn: binding(\.securityOnly)) {
                    Text(verbatim: strings(.filterSecurityOnly))
                }
                .toggleStyle(.checkbox)
                .fixedSize()
            }
            .font(.callout)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ListFilter, Value>) -> Binding<Value> {
        Binding(
            get: { controller.model.filter[keyPath: keyPath] },
            set: { value in
                var filter = controller.model.filter
                filter[keyPath: keyPath] = value
                controller.setFilter(filter)
            }
        )
    }

    /// A menu of switches. Nothing switched on means "all"; the title shows how many are on.
    private func menu<Value: Hashable>(
        _ title: String,
        _ values: [Value],
        _ keyPath: WritableKeyPath<ListFilter, Set<Value>>,
        name: @escaping (Value) -> String
    ) -> some View {
        let selected = filter[keyPath: keyPath]
        return Menu {
            ForEach(values, id: \.self) { value in
                Toggle(
                    isOn: Binding(
                        get: { controller.model.filter[keyPath: keyPath].contains(value) },
                        set: { isOn in
                            var filter = controller.model.filter
                            if isOn {
                                filter[keyPath: keyPath].insert(value)
                            } else {
                                filter[keyPath: keyPath].remove(value)
                            }
                            controller.setFilter(filter)
                        }
                    )
                ) {
                    Text(verbatim: name(value))
                }
            }
        } label: {
            Text(verbatim: selected.isEmpty ? title : "\(title) (\(selected.count))")
        }
        .fixedSize()
        .accessibilityLabel(title)
    }
}
