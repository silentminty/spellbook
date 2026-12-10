import SwiftUI

// Temporary stand-ins replaced task by task.

struct HomeView: View { var body: some View { AllPhotosView() } }
struct PeopleView: View { var initialPerson: String? = nil; var body: some View { Text("People") } }
struct PlacesView: View { var body: some View { Text("Places") } }
struct PlayLibraryView: View { var body: some View { Text("Play") } }
struct PlacesTipView: View { let region: PlaceRegion; var body: some View { Text("Tip") } }
struct ImpossibleDayView: View { var initialCity: String?; var body: some View { Text("Day") } }
struct SettingsView: View { var body: some View { Text("Settings") } }
struct PadRootView: View { var body: some View { PhoneRootView() } }
