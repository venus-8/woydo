import SwiftUI

struct WiFiNetworksView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"

    private var networks: [(ap: WirelessAccessPoint, clients: [RouterClient])] {
        let aps = model.clientsResult?.wirelessAccessPoints ?? []
        let clients = model.clientsResult?.clients.filter(\.isWireless) ?? []
        return aps.map { ap in
            (ap, clients.filter { $0.wirelessInterface == ap.id || ($0.wirelessInterface == nil && $0.ssid == ap.ssid) })
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(copy("wifi.title", "Wi-Fi", "Wi-Fi"))
                    .font(Typo.headlineLg).foregroundStyle(Theme.onSurface)
                Text(copy("wifi.readonly", "Точки доступа, которые передал роутер, и подключённые устройства. Неактивные настройки могут не возвращаться.", "Access points returned by the router and connected devices. Inactive configurations may be omitted."))
                    .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)

                if networks.isEmpty {
                    Text(copy("wifi.empty", "Нет данных о беспроводных сетях", "No wireless network data"))
                        .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).stitchCard()
                } else {
                    ForEach(networks, id: \.ap.id) { network in
                        RowCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Image(systemName: "wifi").foregroundStyle(Theme.success)
                                    Text(network.ap.ssid).font(Typo.titleLg).foregroundStyle(Theme.onSurface)
                                    Spacer()
                                    if !network.ap.enabled {
                                        Text(copy("Отключена", "Disabled", "Desactivada"))
                                            .font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                                    }
                                    Text("\(network.clients.count)")
                                        .font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                                }
                                HStack(spacing: 16) {
                                    if let mode = network.ap.mode { Text(mode.uppercased()) }
                                    if let channel = network.ap.channel { Text(copy("Канал \(channel)", "Channel \(channel)", "Canal \(channel)")) }
                                    if let encryption = network.ap.encryption { Text(encryption.uppercased()) }
                                }
                                .font(Typo.labelSm).foregroundStyle(Theme.onSurfaceVariant)
                                ForEach(network.clients) { client in
                                    HStack {
                                        Text(client.name).font(Typo.bodyMd).foregroundStyle(Theme.onSurface)
                                        Spacer()
                                        if let address = client.ipv4.first {
                                            Text(address).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                                        }
                                    }
                                }
                            }.padding(16)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 16)
        }
        .task { if model.clientsResult == nil { await model.refreshClients() } }
        .refreshable { await model.refreshClients() }
    }

    private func copy(_ key: String, _ russian: String, _ english: String) -> String {
        switch language {
        case "en": key == "wifi.title" ? "Wi-Fi" : (key == "wifi.readonly" ? "Configured access points and connected devices returned by the router. Passwords are never displayed." : english)
        case "es": key == "wifi.title" ? "Wi-Fi" : (key == "wifi.readonly" ? "Puntos de acceso configurados y dispositivos conectados devueltos por el router. Las contraseñas nunca se muestran." : key)
        default: key == "wifi.title" ? "Wi-Fi" : "Точки доступа и подключённые устройства из ответа роутера. Пароли не отображаются."
        }
    }
}
