import KampScoutKit
import SwiftUI

struct FacilityDetailView: View {
    let facility: Facility
    let client: KampScoutClient?
    @Bindable var appModel: AppModel

    var body: some View {
        ReadableScreen {
            if let imageURL = facility.primaryImageURL {
                AsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        Color.secondary.opacity(0.15)
                    default:
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            LabeledContent("Type", value: facility.typeDescription.isEmpty ? "Campground" : facility.typeDescription)
            LabeledContent("Reservable", value: facility.reservable ? "Yes" : "No")

            if !facility.phone.isEmpty {
                LabeledContent("Phone") {
                    if let url = phoneURL(facility.phone) {
                        Link(facility.phone, destination: url)
                    } else {
                        Text(facility.phone)
                    }
                }
            }

            if !facility.email.isEmpty {
                LabeledContent("Email", value: facility.email)
            }

            if let coordinates = facility.coordinateLabel {
                LabeledContent("Coordinates", value: coordinates)
            }

            if let mapURL = mapURL(facility) {
                Link("View in Google Maps", destination: mapURL)
            }

            WrappingText(facility.plainDescription.isEmpty ? "No description available." : facility.plainDescription)

            if !directions.isEmpty {
                Text("Directions")
                    .font(.headline)
                WrappingText(directions)
            }

            NavigationLink {
                CampsiteListView(facility: facility, client: client, appModel: appModel)
            } label: {
                Text("View campsites")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(KampColor.forest)
        }
        .navigationTitle(facility.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private var directions: String {
        HTMLText.plainText(from: facility.directionsHTML)
    }

    private func phoneURL(_ phone: String) -> URL? {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty else {
            return nil
        }
        return URL(string: "tel:\(digits)")
    }

    private func mapURL(_ facility: Facility) -> URL? {
        guard let latitude = facility.latitude, let longitude = facility.longitude else {
            return nil
        }
        return URL(string: "https://www.google.com/maps?q=\(latitude),\(longitude)")
    }
}

/// Body text that stays inside the readable column and grows downward.
struct WrappingText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
