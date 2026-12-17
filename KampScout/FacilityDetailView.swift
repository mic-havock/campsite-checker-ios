import KampScoutKit
import SwiftUI

struct FacilityDetailView: View {
    let facility: Facility
    let client: KampScoutClient?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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

                if let coordinates = facility.coordinateLabel {
                    LabeledContent("Coordinates", value: coordinates)
                }

                Text(facility.plainDescription.isEmpty ? "No description available." : facility.plainDescription)
                    .font(.body)

                NavigationLink {
                    CampsiteListView(facility: facility, client: client)
                } label: {
                    Text("View campsites")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(KampColor.forest)
            }
            .padding()
        }
        .navigationTitle(facility.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func phoneURL(_ phone: String) -> URL? {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty else {
            return nil
        }
        return URL(string: "tel:\(digits)")
    }
}
