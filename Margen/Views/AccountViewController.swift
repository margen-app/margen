import Combine
import UIKit

/// The consent feedback shown under the switch, kept pure so it can be
/// asserted in tests. It is derived from the service state instead of a
/// one-shot message, so it updates when the server confirms a change and it
/// never describes a pending opt-in as active.
enum AnalyticsConsentStatusCopy {
    static func text(pending: AnalyticsPendingConsent?, isEnabled: Bool) -> String {
        switch pending {
        case .some(.grant):
            return "Activación pendiente: aún no se envía nada. El servidor debe confirmar el permiso y, si no hay conexión, se reintentará. Puedes seguir leyendo mientras tanto."
        case .some(.revoke):
            return "Desactivadas en este iPhone: se dejó de recopilar y se descartó lo pendiente. La desactivación se sincronizará con el servidor en cuanto haya conexión."
        case .none:
            return isEnabled
                ? "Estadísticas activas: solo se envía actividad cuando el servidor confirma el permiso."
                : "Estadísticas desactivadas."
        }
    }
}

/// **Cuenta**: an optional, modest entry point from **Inicio**. It offers
/// email/password Supabase sign-in and sign-up with an optional username, the
/// separate opt-in statistics consent, and sign-out. Guests keep the whole
/// reading experience without opening this screen.
final class AccountViewController: UIViewController {
    private enum Mode {
        case signIn
        case signUp
    }

    private typealias Style = MargenTheme.Companion
    private let palette = MargenTheme.TabContent.self
    private let auth: SupabaseAuthController
    private let analytics: AnalyticsService

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let emailField = UITextField()
    private let passwordField = UITextField()
    private let usernameField = UITextField()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var cancellables: Set<AnyCancellable> = []
    private var isBusy = false
    private var statusMessage: String?
    private var showsErrorStatus = false

    init(auth: SupabaseAuthController, analytics: AnalyticsService) {
        self.auth = auth
        self.analytics = analytics
        super.init(nibName: nil, bundle: nil)
        title = "Cuenta"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
        )

        configureFields()
        buildLayout()

        auth.$session
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        analytics.$isEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        analytics.$pendingCount
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        analytics.$pendingConsent
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)

        render()
    }

    private func configureFields() {
        emailField.placeholder = "correo@ejemplo.com"
        emailField.keyboardType = .emailAddress
        emailField.autocapitalizationType = .none
        emailField.autocorrectionType = .no
        emailField.textContentType = .emailAddress

        passwordField.placeholder = "Contraseña (mínimo 6 caracteres)"
        passwordField.isSecureTextEntry = true
        passwordField.textContentType = .password
        passwordField.autocapitalizationType = .none
        passwordField.autocorrectionType = .no

        usernameField.placeholder = "Nombre visible (opcional)"
        usernameField.textContentType = .nickname
        usernameField.autocapitalizationType = .words

        emailField.accessibilityLabel = "Correo electrónico"
        passwordField.accessibilityLabel = "Contraseña, mínimo 6 caracteres"
        usernameField.accessibilityLabel = "Nombre visible, opcional"
        for field in [emailField, passwordField, usernameField] {
            field.borderStyle = .none
            field.font = palette.font(.body)
            field.adjustsFontForContentSizeCategory = true
            field.tintColor = Style.marginal
            field.textColor = Style.text
            let padding = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
            field.leftView = padding
            field.leftViewMode = .always
            let trailing = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
            field.rightView = trailing
            field.rightViewMode = .always
            MargenTheme.Interface.card(field, fill: Style.inset, radius: 12)
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        }
    }

    private func buildLayout() {
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = MargenTheme.Spacing.l
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        let preferredWidth = contentStack.widthAnchor.constraint(
            equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -40
        )
        preferredWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 600),
            preferredWidth,
        ])
    }

    private func render() {
        contentStack.arrangedSubviews.forEach {
            contentStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let invitation = "La cuenta es opcional. Puedes seguir leyendo como invitado: la biblioteca, el avance y Repaso se guardan en este iPhone."
        if auth.session == nil {
            let guest = MargiSectionScene(context: .welcome)
            guest.update(
                title: "Lees como invitado", detail: invitation,
                context: .welcome, fill: Style.inset
            )
            contentStack.addArrangedSubview(guest)
        } else {
            let icon = UIImageView(image: UIImage(
                systemName: "person.crop.circle", withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2)
            ))
            icon.tintColor = Style.marginal
            icon.accessibilityElementsHidden = true
            icon.setContentHuggingPriority(.required, for: .horizontal)
            let sessionTitle = makeHeader("Tu cuenta")
            palette.style(sessionTitle, as: .largeTitle, weight: .bold, pointSize: 32)
            let identity = UIStackView(arrangedSubviews: [icon, sessionTitle])
            identity.alignment = .center
            identity.spacing = 10
            contentStack.addArrangedSubview(makeCard([identity, makeNote(invitation)], fill: Style.inset))
        }

        guard auth.isConfigured else {
            contentStack.addArrangedSubview(makeCard([
                makeHeader("Cuentas no configuradas"),
                makeNote("Esta compilación no tiene un proyecto de Supabase. Todo el contenido local sigue disponible."),
            ]))
            return
        }

        if let session = auth.session {
            renderSignedIn(session)
        } else {
            renderSignedOut()
        }
    }

    private func renderSignedIn(_ session: SupabaseAuthSession) {
        var accountDetails: [UIView] = [makeHeader(session.user.email ?? "Sesión iniciada")]
        if let username = session.user.username {
            accountDetails.append(makeNote("Nombre visible: \(username)"))
        }
        accountDetails.append(makeNote(
            "Tu sesión se guarda en el llavero de este iPhone. Si vence y no hay conexión, puedes seguir leyendo."
        ))
        contentStack.addArrangedSubview(makeCard(accountDetails))

        var statistics: [UIView] = [makeHeader("Estadísticas de uso")]
        statistics.append(makeNote(
            "Si lo activas, Margen envía a su servidor solo actividad estructurada: días que abres la app, importaciones por formato, segundos de lectura y de escucha, intentos de Repaso sin respuestas ni nota, ayudas que recibes y metadatos de las solicitudes de IA con el consumo real que informa el proveedor."
        ))
        statistics.append(makeNote(
            "Usa códigos por cuenta para reconocer el mismo documento o intento de Repaso. Nunca envía títulos, nombres de archivo, rutas, párrafos, texto reconocido, explicaciones, preguntas, respuestas, citas ni tu puntuación. Este permiso es independiente de la ayuda del fragmento, el audio en la nube y Repaso."
        ))

        let consentSwitch = UISwitch()
        consentSwitch.onTintColor = Style.olive
        consentSwitch.isOn = session.userID.map { analytics.isGranted(for: $0) } ?? false
        consentSwitch.accessibilityLabel = "Enviar estadísticas de uso"
        consentSwitch.addAction(UIAction { [weak self] action in
            guard let self, let control = action.sender as? UISwitch else { return }
            Task { @MainActor in
                await self.analytics.setConsent(control.isOn)
                // The status line below the switch is derived from the
                // service's pending state, so it never claims an activation
                // before the server confirms it and it updates on confirmation.
                self.render()
            }
        }, for: .valueChanged)

        let consentLabel = makeLabel("Enviar estadísticas de uso", .body, .semibold, Style.text)
        consentLabel.isAccessibilityElement = false
        consentSwitch.setContentHuggingPriority(.required, for: .horizontal)
        consentSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
        let consentRow = UIStackView(arrangedSubviews: [consentLabel, consentSwitch])
        consentRow.axis = .vertical
        consentRow.alignment = .leading
        consentRow.spacing = MargenTheme.Spacing.s
        consentRow.insetsLayoutMarginsFromSafeArea = false
        consentRow.isLayoutMarginsRelativeArrangement = true
        let alignment = CGRect(origin: .zero, size: consentSwitch.intrinsicContentSize)
        let frame = consentSwitch.frame(forAlignmentRect: alignment)
        let horizontal = max(0, alignment.minX - frame.minX, frame.maxX - alignment.maxX)
        let vertical = max(0, alignment.minY - frame.minY, frame.maxY - alignment.maxY)
        consentRow.layoutMargins = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        statistics.append(consentRow)

        statistics.append(makeStatus(AnalyticsConsentStatusCopy.text(
            pending: analytics.pendingConsent,
            isEnabled: analytics.isEnabled
        )))

        if analytics.pendingCount > 0 {
            statistics.append(makeNote(
                "\(analytics.pendingCount) eventos esperando conexión. Se envían solo con esta cuenta y con el permiso activo."
            ))
        }

        contentStack.addArrangedSubview(makeCard(statistics, fill: Style.inset))
        let signOut = UIButton(type: .system)
        signOut.configuration = MargenTheme.Interface.action(
            "Cerrar sesión", symbol: "rectangle.portrait.and.arrow.right",
            fill: Style.inset, foreground: Style.destructiveText
        )
        signOut.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        signOut.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.auth.signOut()
                self.showsErrorStatus = false
                self.statusMessage = "Sesión cerrada. Sigues como invitado."
                self.render()
            }
        }, for: .primaryActionTriggered)
        contentStack.addArrangedSubview(signOut)

        if let statusMessage {
            contentStack.addArrangedSubview(makeCard(
                [makeStatus(statusMessage, isError: showsErrorStatus)],
                fill: showsErrorStatus ? Style.errorFill : Style.successFill
            ))
        }
    }

    private func renderSignedOut() {
        let fields: [UIView] = [
            makeHeader("Iniciar sesión o crear una cuenta"),
            labeledField("Correo electrónico", emailField),
            labeledField("Contraseña", passwordField),
            labeledField("Nombre visible (opcional)", usernameField),
        ]
        contentStack.addArrangedSubview(makeCard(fields))

        let signIn = makePrimaryButton("Iniciar sesión") { [weak self] in
            self?.submit(.signIn)
        }
        let signUp = UIButton(type: .system)
        signUp.configuration = MargenTheme.Interface.action(
            "Crear cuenta", fill: Style.selection, foreground: Style.text
        )
        signUp.isEnabled = !isBusy
        signUp.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        signUp.addAction(UIAction { [weak self] _ in self?.submit(.signUp) }, for: .primaryActionTriggered)

        if isBusy {
            let row = UIStackView(arrangedSubviews: [spinner, makeLabel("Conectando…", .footnote, .regular, .secondaryLabel)])
            row.axis = .horizontal
            row.spacing = MargenTheme.Spacing.s
            spinner.startAnimating()
            contentStack.addArrangedSubview(row)
        } else {
            contentStack.addArrangedSubview(signIn)
        }
        contentStack.addArrangedSubview(signUp)

        contentStack.addArrangedSubview(makeNote(
            "Con una cuenta podrás activar estadísticas de uso. El nombre visible es opcional; el correo no se guarda en la base de estadísticas."
        ))

        if let statusMessage {
            contentStack.addArrangedSubview(makeCard(
                [makeStatus(statusMessage, isError: showsErrorStatus)],
                fill: showsErrorStatus ? Style.errorFill : Style.successFill
            ))
        }
    }

    // MARK: - Actions

    private func submit(_ mode: Mode) {
        guard !isBusy else { return }
        view.endEditing(true)
        statusMessage = nil
        showsErrorStatus = false
        isBusy = true
        render()

        let email = emailField.text ?? ""
        let password = passwordField.text ?? ""
        let username = usernameField.text

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                switch mode {
                case .signIn:
                    try await self.auth.signIn(email: email, password: password)
                    self.passwordField.text = nil
                    self.statusMessage = "Sesión iniciada."
                case .signUp:
                    switch try await self.auth.signUp(email: email, password: password, username: username) {
                    case .signedIn:
                        self.passwordField.text = nil
                        self.statusMessage = "Cuenta creada. Activa las estadísticas si quieres enviar actividad."
                    case .confirmationRequired:
                        self.statusMessage = "Cuenta creada. Revisa tu correo y confirma la cuenta para iniciar sesión."
                    }
                }
            } catch {
                self.showsErrorStatus = true
                self.statusMessage = error.localizedDescription
            }
            self.isBusy = false
            self.render()
        }
    }

    // MARK: - Small builders

    private func makeHeader(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = palette.font(.title3, weight: .semibold)
        label.textColor = Style.text
        label.accessibilityTraits = .header
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makeNote(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = palette.font(.footnote)
        label.textColor = Style.muted
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makeStatus(_ text: String, isError: Bool = false) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = palette.font(.footnote, weight: .semibold)
        label.textColor = isError ? Style.destructiveText : Style.text
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makeLabel(
        _ text: String,
        _ style: UIFont.TextStyle,
        _ weight: UIFont.Weight,
        _ color: UIColor
    ) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = palette.font(style, weight: weight)
        label.textColor = color
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func labeledField(_ title: String, _ field: UITextField) -> UIView {
        let label = makeNote(title)
        label.isAccessibilityElement = false
        let stack = UIStackView(arrangedSubviews: [label, field])
        stack.axis = .vertical
        stack.spacing = 4
        return stack
    }

    private func makeCard(_ rows: [UIView], fill: UIColor? = nil) -> UIView {
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 10
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        MargenTheme.Interface.card(stack, fill: fill ?? Style.surface, radius: palette.tileRadius)
        return stack
    }

    private func makePrimaryButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.configuration = MargenTheme.Interface.action(title, fill: Style.marker, foreground: Style.ink)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }
}
