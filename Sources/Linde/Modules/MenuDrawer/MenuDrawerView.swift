import SwiftUI
import AppKit

struct MenuDrawerView: View {
    @ObservedObject var module: MenuDrawerModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Cajón de iconos", systemImage: "square.grid.2x2").font(.headline)
                Spacer()
                if module.loading { ProgressView().controlSize(.small) }
                Button { module.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Actualizar")
                    .disabled(module.collapsed || module.loading)
            }
            if !module.trusted {
                Text("Permite Accesibilidad para detectar y abrir iconos de otras aplicaciones.")
                    .foregroundStyle(.secondary)
                Button("Autorizar Accesibilidad", action: module.requestPermission)
                Spacer()
            } else if module.needsInstall {
                Text("Para que los iconos del cajón desaparezcan de la barra, Linde tiene que estar en la carpeta Aplicaciones.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Mover a Aplicaciones", action: module.installInApplications)
                    .buttonStyle(.borderedProminent)
                if let message = module.message {
                    Text(message).font(.caption).foregroundStyle(.orange)
                }
                Spacer()
            } else {
                if module.drawer.isEmpty && !module.loading {
                    Spacer()
                    VStack(spacing: 6) {
                        Image(systemName: "hand.draw").font(.system(size: 26)).foregroundStyle(.secondary)
                        Text("El cajón está vacío").font(.callout.weight(.medium))
                        Text("Mantén ⌘ y arrastra un icono de la barra a la izquierda del separador |, junto al cajón.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach(module.drawer) { item in tile(item) }
                        }.padding(2)
                    }
                    Text("Para sacar un icono, mantén ⌘ sobre la barra y arrástralo a la derecha del separador.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let message = module.message {
                    Text(message).font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                HStack {
                    Text("\(module.drawer.count) iconos").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if module.collapsed {
                        Button("Mostrar en la barra", action: module.showInBar)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 350, height: 390)
    }

    private func tile(_ item: DrawerItem) -> some View {
        Button { module.open(item) } label: {
            VStack(spacing: 4) {
                if let image = NSRunningApplication(processIdentifier: item.pid)?.icon {
                    Image(nsImage: image).resizable().scaledToFit().frame(width: 30, height: 30)
                } else {
                    Image(systemName: "app").font(.system(size: 25)).frame(width: 30, height: 30)
                }
                Text(item.appName).font(.system(size: 10)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.name)
        .accessibilityLabel(item.name)
    }
}
