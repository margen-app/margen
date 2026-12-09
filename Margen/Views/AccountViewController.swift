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
        view.backgroundColor = .systemBackground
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

        for field in [emailField, passwordField, usernameField] {
            field.borderStyle = .roundedRect
            field.font = MargenTheme.sans(.body)
            field.adjustsFontForContentSizeCategory = true
        }
    }

    private func buildLayout() {
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = MargenTheme.Spacing.l
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: MargenTheme.contentMargin),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -MargenTheme.contentMargin),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -MargenTheme.contentMargin * 2),
        ])
    }

    private func render() {
        contentStack.arrangedSubviews.forEach {
            contentStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        contentStack.addArrangedSubview(makeNote(
            "La cuenta es opcional. Puedes seguir leyendo como invitado: la biblioteca, el avance y Repaso se guardan en este iPhone."
        ))

        guard auth.isConfigured else {
            contentStack.addArrangedSubview(makeHeader("Cuentas no configuradas"))
            contentStack.addArrangedSubview(makeNote(
                "Esta compilación no tiene un proyecto de Supabase. Todo el contenido local sigue disponible."
            ))
            return
        }

        if let session = auth.session {
            renderSignedIn(session)
        } else {
            renderSignedOut()
        }
    }

    private func renderSignedIn(_ session: SupabaseAuthSession) {
        contentStack.addArrangedSubview(makeHeader(session.user.email ?? "Sesión iniciada"))
        if let username = session.user.username {
            contentStack.addArrangedSubview(makeNote("Nombre visible: \(username)"))
        }
        contentStack.addArrangedSubview(makeNote(
            "Tu sesión se guarda en el llavero de este iPhone. Si vence y no hay conexión, puedes seguir leyendo."
        ))

        contentStack.addArrangedSubview(makeHeader("Estadísticas de uso"))
        contentStack.addArrangedSubview(makeNote(
            "Si lo activas, Margen envía a su servidor solo actividad estructurada: días que abres la app, importaciones terminadas o fallidas por formato, segundos de lectura y de escucha, intentos de Repaso sin respuestas ni nota, y metadatos de las solicitudes de IA con el consumo real que informa el proveedor."
        ))
        contentStack.addArrangedSubview(makeNote(
            "Nunca envía títulos, nombres de archivo, rutas, párrafos, texto reconocido, explicaciones, preguntas, respuestas, citas ni tu puntuación. Este permiso es independiente de la ayuda del fragmento, el audio en la nube y Repaso."
        ))

        let consentSwitch = UISwitch()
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

        let consentRow = UIStackView(arrangedSubviews: [
            makeLabel("Enviar estadísticas de uso", .body, .semibold, .label),
            consentSwitch,
        ])
        consentRow.axis = .horizontal
        consentRow.alignment = .center
        consentRow.spacing = MargenTheme.Spacing.m
        contentStack.addArrangedSubview(consentRow)

        contentStack.addArrangedSubview(makeStatus(AnalyticsConsentStatusCopy.text(
            pending: analytics.pendingConsent,
            isEnabled: analytics.isEnabled
        )))

        if analytics.pendingCount > 0 {
            contentStack.addArrangedSubview(makeNote(
                "\(analytics.pendingCount) eventos esperando conexión. Se envían solo con esta cuenta y con el permiso activo."
            ))
        }

        let signOut = UIButton(type: .system)
        signOut.configuration = .bordered()
        signOut.configuration?.title = "Cerrar sesión"
        signOut.configuration?.baseForegroundColor = .systemRed
        signOut.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        signOut.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.auth.signOut()
                self.statusMessage = "Sesión cerrada. Sigues como invitado."
                self.render()
            }
        }, for: .primaryActionTriggered)
        contentStack.addArrangedSubview(signOut)

        if let statusMessage {
            contentStack.addArrangedSubview(makeStatus(statusMessage))
        }
    }

    private func renderSignedOut() {
        contentStack.addArrangedSubview(makeHeader("Iniciar sesión o crear una cuenta"))
        contentStack.addArrangedSubview(emailField)
        contentStack.addArrangedSubview(passwordField)
        contentStack.addArrangedSubview(usernameField)

        let signIn = makePrimaryButton("Iniciar sesión") { [weak self] in
            self?.submit(.signIn)
        }
        let signUp = UIButton(type: .system)
        signUp.configuration = .bordered()
        signUp.configuration?.title = "Crear cuenta"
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
            contentStack.addArrangedSubview(makeStatus(statusMessage))
        }
    }

    // MARK: - Actions

    private func submit(_ mode: Mode) {
        guard !isBusy else { return }
        view.endEditing(true)
        statusMessage = nil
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
        label.font = MargenTheme.sans(.title3, weight: .semibold)
        label.textColor = .label
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makeNote(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.sans(.footnote)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makeStatus(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.sans(.footnote, weight: .semibold)
        label.textColor = .label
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
        label.font = MargenTheme.sans(style, weight: weight)
        label.textColor = color
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makePrimaryButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.configuration = .borderedProminent()
        button.configuration?.title = title
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }
}