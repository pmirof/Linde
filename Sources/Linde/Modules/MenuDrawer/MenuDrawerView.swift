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
            } else if module.showsGuide {
                DrawerGuide(removable: module.editableInPanel, done: module.dismissGuide)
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
                            ForEach(module.drawer) { item in
                                DrawerTile(item: item, removable: module.editableInPanel,
                                           open: { module.open(item) }, remove: { module.remove(item) })
                            }
                        }.padding(2)
                    }
                    Text(module.editableInPanel
                         ? "Para sacar un icono, pulsa su ✕ o arrástralo con ⌘ a la derecha del separador."
                         : "Para sacar un icono, mantén ⌘ sobre la barra y arrástralo a la derecha del separador.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let message = module.message {
                    Text(message).font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                if module.editableInPanel {
                    HStack {
                        Text("Guardar aquí los iconos de apps nuevas").font(.caption)
                        Spacer()
                        Toggle("Guardar aquí los iconos de apps nuevas", isOn: $module.autoAdd)
                            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                    }
                }
                HStack {
                    Text("⌃⌥C abre el cajón").font(.caption).foregroundStyle(.secondary)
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
}

private struct DrawerTile: View {
    let item: DrawerItem
    let removable: Bool
    let open: () -> Void
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 4) {
                if let image = NSRunningApplication(processIdentifier: item.pid)?.icon {
                    Image(nsImage: image).resizable().scaledToFit().frame(width: 30, height: 30)
                } else {
                    Image(systemName: "app").font(.system(size: 25)).frame(width: 30, height: 30)
                }
                Text(item.appName).font(.system(size: 10)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(hovering ? 0.11 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if removable && hovering {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.secondary)
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .help("Sacar del cajón")
                .offset(x: 4, y: -4)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Abrir", action: open)
            if removable { Button("Sacar del cajón", action: remove) }
        }
        .help(item.name)
        .accessibilityLabel(item.name)
        .accessibilityAction(named: "Sacar del cajón") { if removable { remove() } }
    }
}

/// Shown the first time the drawer opens: an icon dragged with ⌘ past the divider disappears.
private struct DrawerGuide: View {
    let removable: Bool
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.animation(paused: reduceMotion)) { context in
                let cycle = 3.6
                let t = reduceMotion ? 0.5 : context.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: cycle) / cycle
                MiniBar(t: t)
            }
            .frame(height: 58)
            .accessibilityHidden(true)
            step(1, "Mantén ⌘ con el puntero sobre la barra de menús.")
            step(2, "Arrastra un icono a la izquierda del separador |.")
            step(3, "Suelta ⌘: el icono desaparece de la barra y queda en este cajón.")
            Text(removable ? "Para sacarlo, pulsa la ✕ que aparece al pasar el puntero por su icono en el cajón."
                           : "Para sacarlo, arrástralo con ⌘ a la derecha del separador.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            HStack {
                Spacer()
                Button("Entendido", action: done)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)").font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18).background(Circle().fill(Color.accentColor))
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MiniBar: View {
    let t: Double

    var body: some View {
        let move = smooth((t - 0.18) / 0.38)
        let fade = 1 - smooth((t - 0.68) / 0.12)
        let holding = t > 0.08 && t < 0.62
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.07))
            Text("|").font(.system(size: 15, weight: .light)).offset(x: -6).opacity(holding ? 1 : 0)
            Image(systemName: "square.grid.2x2").offset(x: 18)
            Image(systemName: "wifi").offset(x: 82)
            Image(systemName: "battery.75percent").offset(x: 112)
            Image(systemName: "cloud.fill")
                .offset(x: 50 - 104 * move, y: -9 * sin(.pi * move))
                .opacity(fade)
                .overlay {
                    Image(systemName: "cursorarrow").font(.system(size: 13))
                        .offset(x: 58 - 104 * move, y: 9 - 9 * sin(.pi * move))
                        .opacity(holding ? 1 : 0)
                }
            Text("⌘").font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.secondary.opacity(0.6)))
                .offset(x: -118).opacity(holding ? 1 : 0.25)
        }
        .font(.system(size: 14))
        .animation(.easeOut(duration: 0.15), value: holding)
    }

    private func smooth(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return c * c * (3 - 2 * c)
    }
}
