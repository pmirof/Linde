import SwiftUI
import AppKit

struct MenuDrawerView: View {
    @ObservedObject var module: MenuDrawerModule
    @State private var editing = false
    @State private var confirmHide = false

    private var displayed: [DrawerItem] {
        if editing || !module.modern || module.selected.isEmpty { return module.items }
        return module.items.filter { module.selected.contains($0.bundle) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Cajón de iconos", systemImage: "square.grid.2x2").font(.headline)
                Spacer()
                if module.loading { ProgressView().controlSize(.small) }
                Button { module.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Actualizar")
                    .disabled(module.collapsed || module.pending || module.loading)
                if module.modern {
                    Button(editing ? "Listo" : "Editar") { editing.toggle() }
                        .disabled(module.collapsed || module.pending)
                }
            }
            if !module.trusted {
                Text("Permite Accesibilidad para detectar y abrir iconos de otras aplicaciones.")
                    .foregroundStyle(.secondary)
                Button("Autorizar Accesibilidad", action: module.requestPermission)
                Spacer()
            } else {
                if module.modern && editing {
                    Text("Selecciona aplicaciones para el cajón. Se ocultan por aplicación, no por icono.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if displayed.isEmpty && !module.loading {
                    Spacer()
                    Text("No hay iconos disponibles").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
                            ForEach(displayed) { item in tile(item) }
                        }.padding(2)
                    }
                }
                Text(module.modern
                     ? "Ocultación experimental. Al abrir un icono se restaura la barra. Algunos extras de Apple pueden desaparecer temporalmente."
                     : "Mantén ⌘ y arrastra los iconos a la izquierda del separador |. La cuadrícula lista los elementos detectados.")
                    .font(.caption).foregroundStyle(.secondary)
                if let message = module.message {
                    Text(message).font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                HStack {
                    Text("\(displayed.count) iconos").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if module.collapsed || module.pending {
                        Button("Mostrar todos") { module.restore() }
                    } else {
                        Button(module.modern ? "Ocultar selección" : "Ocultar iconos") {
                            if module.modern { confirmHide = true } else { module.hide() }
                        }
                        .disabled(module.loading || (module.modern && (!module.experimentalAvailable || module.hideable.isEmpty)))
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 350, height: 390)
        .confirmationDialog("Ocultación experimental", isPresented: $confirmHide, titleVisibility: .visible) {
            Button("Ocultar aplicaciones seleccionadas") { editing = false; module.hide() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("macOS 27 utiliza una API privada. Algunos extras del sistema pueden desaparecer. Mostrar todos, pulsar otro icono de la barra o desactivar el módulo restaura la barra.")
        }
    }

    private func tile(_ item: DrawerItem) -> some View {
        let chosen = module.selected.contains(item.bundle)
        return Button {
            if editing { module.toggleSelection(item) } else { module.open(item) }
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    if let image = NSRunningApplication(processIdentifier: item.pid)?.icon {
                        Image(nsImage: image).resizable().scaledToFit().frame(width: 30, height: 30)
                    } else {
                        Image(systemName: "app").font(.system(size: 25)).frame(width: 30, height: 30)
                    }
                    if editing && chosen {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                            .offset(x: 6, y: -4)
                    }
                }
                Text(item.appName).font(.system(size: 10)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(RoundedRectangle(cornerRadius: 9).fill(chosen && editing ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(module.pending || (editing && item.bundle.hasPrefix("com.apple.")))
        .help(item.name)
        .accessibilityLabel(item.name)
    }
}
