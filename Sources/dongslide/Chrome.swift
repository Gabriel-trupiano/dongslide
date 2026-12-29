import SwiftUI

/// Couleurs et contrôles « chrome rose » de l'app.
enum Chrome {
    static let ink = Color(red: 0.36, green: 0.09, blue: 0.24)
    static let softInk = Color(red: 0.36, green: 0.09, blue: 0.24).opacity(0.72)
    static let shadow = Color(red: 0.62, green: 0.16, blue: 0.40).opacity(0.28)

    /// Reflets d'un métal poli : l'alternance clair / foncé crée l'effet chrome.
    static let metal = LinearGradient(stops: [
        .init(color: Color(red: 1.00, green: 0.97, blue: 0.99), location: 0),
        .init(color: Color(red: 0.98, green: 0.80, blue: 0.89), location: 0.30),
        .init(color: Color(red: 0.93, green: 0.62, blue: 0.77), location: 0.49),
        .init(color: Color(red: 1.00, green: 0.88, blue: 0.94), location: 0.54),
        .init(color: Color(red: 0.97, green: 0.74, blue: 0.86), location: 1),
    ], startPoint: .top, endPoint: .bottom)

    static let backdrop = LinearGradient(stops: [
        .init(color: Color(red: 1.00, green: 0.95, blue: 0.98), location: 0),
        .init(color: Color(red: 0.97, green: 0.79, blue: 0.88), location: 0.28),
        .init(color: Color(red: 1.00, green: 0.92, blue: 0.96), location: 0.46),
        .init(color: Color(red: 0.94, green: 0.72, blue: 0.84), location: 0.78),
        .init(color: Color(red: 0.99, green: 0.88, blue: 0.94), location: 1),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let fill = LinearGradient(colors: [
        Color(red: 1.00, green: 0.50, blue: 0.74), Color(red: 0.86, green: 0.18, blue: 0.52),
    ], startPoint: .top, endPoint: .bottom)

    static let groove = Color(red: 0.62, green: 0.20, blue: 0.42).opacity(0.20)

    static let rim = LinearGradient(colors: [
        .white, Color(red: 0.88, green: 0.52, blue: 0.70), .white.opacity(0.8),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct ChromeCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.58)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Chrome.rim, lineWidth: 1))
            .shadow(color: Chrome.shadow.opacity(0.45), radius: 8, y: 4)
    }
}

struct ChromeToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Button {
                withAnimation(.spring(duration: 0.25)) { configuration.isOn.toggle() }
            } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(Chrome.groove)
                    Capsule().fill(Chrome.fill).opacity(configuration.isOn ? 1 : 0)
                    Circle().fill(Chrome.metal)
                        .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                        .shadow(color: Chrome.shadow, radius: 2, y: 1)
                        .padding(3)
                }
                .frame(width: 46, height: 26)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct ChromeSlider<Accessory: View>: View {
    let title: String
    let caption: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Contrôle facultatif, affiché entre le titre et la valeur.
    @ViewBuilder var accessory: Accessory

    private let knob: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).fontWeight(.semibold)
                Spacer()
                accessory
                Text(caption).frame(minWidth: 36, alignment: .trailing).foregroundStyle(Chrome.softInk).monospacedDigit()
            }
            GeometryReader { proxy in
                let travel = proxy.size.width - knob
                let position = travel * (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                ZStack(alignment: .leading) {
                    Capsule().fill(Chrome.groove).frame(height: 10)
                    Capsule().fill(Chrome.fill).frame(width: position + knob / 2, height: 10)
                    Circle().fill(Chrome.metal)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1))
                        .shadow(color: Chrome.shadow, radius: 3, y: 2)
                        .frame(width: knob, height: knob)
                        .offset(x: position)
                }
                .frame(height: knob)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let ratio = ((drag.location.x - knob / 2) / travel).clamped(to: 0...1)
                    value = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                })
            }
            .frame(height: knob)
        }
        .accessibilityRepresentation { Slider(value: $value, in: range) { Text(title) } }
    }
}

extension ChromeSlider where Accessory == EmptyView {
    init(title: String, caption: String, value: Binding<Double>, range: ClosedRange<Double>) {
        self.init(title: title, caption: caption, value: value, range: range) { EmptyView() }
    }
}

struct ActionPicker: View {
    let title: String
    @Binding var selection: SlideAction

    var body: some View {
        HStack {
            Text(title).fontWeight(.semibold)
            Spacer(minLength: 12)
            ChromePicker(options: SlideAction.allCases, title: \.title, selection: $selection)
        }
    }
}

/// Choix parmi quelques options, avec une pastille chrome sur celle qui est active.
struct ChromePicker<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation(.spring(duration: 0.25)) { selection = option }
                } label: {
                    Text(title(option)).fixedSize()
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background {
                            if selection == option {
                                Capsule().fill(Chrome.metal)
                                    .overlay(Capsule().inset(by: 0.5).stroke(.white, lineWidth: 1))
                                    .shadow(color: Chrome.shadow, radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Chrome.groove.opacity(0.7)))
    }
}

struct ChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Chrome.metal))
            .overlay(Capsule().inset(by: 0.5).stroke(Chrome.rim, lineWidth: 1))
            .shadow(color: Chrome.shadow, radius: 3, y: 2)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
