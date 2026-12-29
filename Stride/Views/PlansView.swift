import SwiftUI
import StoreKit
import AuthenticationServices

@MainActor
struct PlansView: View {
    @EnvironmentObject private var membership: MembershipStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String?
    @State private var confirmCloud = false

    private var selectedProduct: Product? {
        membership.products.first { $0.id == selectedID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                offlineCard
                premiumCard
                if membership.configured && !membership.isSignedIn {
                    accountCard
                }
                if membership.isPremium {
                    Button(membership.cloudActive ? "Back to Stride" : "Enable cloud backup") {
                        if membership.cloudActive { dismiss() }
                        else { confirmCloud = true }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!membership.cloudReady)
                } else {
                    Button {
                        if let product = selectedProduct { Task { await membership.buy(product) } }
                    } label: {
                        Label(selectedProduct.map { "Buy Premium · " + $0.displayPrice } ?? "Buy Premium", systemImage: "arrow.right")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!membership.configured || selectedProduct == nil || !membership.isSignedIn || membership.purchasing)
                    .opacity(!membership.configured || selectedProduct == nil || !membership.isSignedIn ? 0.50 : 1)
                }
                if let message = membership.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
                if membership.loading || membership.purchasing {
                    ProgressView().frame(maxWidth: .infinity)
                }
                Button("Restore purchases") { Task { await membership.restore() } }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .disabled(membership.purchasing)
                Text("Auto-renewable subscriptions are billed by Apple. Review the billing period and price in the Apple purchase sheet. Cancel or manage your subscription in Apple Account settings.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if let url = membership.privacyURL { Link("Privacy policy", destination: url) }
                    Spacer()
                    if let url = membership.termsURL { Link("Terms of use", destination: url) }
                }.font(.caption)
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("Choose your plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }.fontWeight(.semibold)
            }
        }
        .task {
            await membership.loadProducts()
            selectDefault()
        }
        .onChange(of: membership.products.map(\.id)) { _, _ in selectDefault() }
        .confirmationDialog("Enable cloud backup?", isPresented: $confirmCloud, titleVisibility: .visible) {
            Button("Enable cloud backup") { membership.enableCloud(); dismiss() }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Your saved GPS routes, dates, workout statistics and daily step summaries will be uploaded to your Stride cloud account. Tracking remains local when offline. You can disable future uploads at any time.")
        }
    }

    private func selectDefault() {
        if selectedProduct == nil {
            selectedID = membership.products.first(where: { $0.id == membership.annualID })?.id ?? membership.products.first?.id
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("stride. PLUS", systemImage: "sparkles").font(.subheadline.weight(.heavy))
                Spacer()
                Image(systemName: "cloud.fill").font(.system(size: 35))
            }
            .foregroundStyle(Theme.mint)
            Text("Your progress.\nAlways with you.")
                .font(.system(size: 30, weight: .bold)).tracking(-1.2)
                .foregroundStyle(.white)
            Text("Back up your activity history and restore it when you change phones.")
                .font(.subheadline).foregroundStyle(Theme.heroText)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Theme.hero, Theme.heroEnd], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 23))
    }

    private var offlineCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Offline", systemImage: "iphone").font(.title3.bold())
                Spacer()
                Text("Free").font(.title3.bold())
            }
            feature("Step counting, GPS recording, goals and insights")
            feature("Activity data stored on your iPhone")
            feature("No account or subscription required")
            Button("Continue offline") {
                membership.disableCloud()
                dismiss()
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
            Text("GPS recording works without mobile data; map imagery may require internet.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 19))
    }

    private var premiumCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Premium", systemImage: "sparkles").font(.title3.bold())
                Spacer()
                Text(membership.isPremium ? "Active" : selectedProduct?.displayPrice ?? "Coming soon")
                    .font(.headline).foregroundStyle(Theme.accent)
            }
            feature("Everything in Offline")
            feature("Opt-in cloud backup and synchronization")
            feature("Restore your recorded history on a new device")
            feature("Advanced exploration, monthly reports and on-device AI")
            feature("Optional private group challenges")
            feature("Expanded Life village and adaptive walking challenges")
            Text("Life photos and preferences remain on this device.").font(.caption).foregroundStyle(.secondary)
            if !membership.products.isEmpty {
                ForEach(membership.products.sorted { $0.id == membership.monthlyID && $1.id != membership.monthlyID }) { product in
                    Button {
                        selectedID = product.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(product.displayName).font(.subheadline.bold())
                                Text(product.displayPrice + " / " + membership.billingPeriod(product))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: selectedID == product.id ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(Theme.accent)
                        }
                        .foregroundStyle(.primary)
                        .padding(12)
                        .background(selectedID == product.id ? Theme.soft : Theme.background, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                HStack(spacing: 8) {
                    placeholderPlan("Monthly")
                    placeholderPlan("Yearly")
                }
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Theme.accent, lineWidth: 1.5))
    }

    private func placeholderPlan(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.bold())
            Text("App Store pricing").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect your cloud account").font(.headline)
            Text("Sign in with Apple before buying Premium so the subscription can be linked to your cloud account.")
                .font(.footnote).foregroundStyle(.secondary)
            if let nonce = membership.signInNonce {
                SignInWithAppleButton(.continue) { request in
                    request.nonce = nonce
                } onCompletion: { result in
                    Task { await membership.completeSignIn(result) }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 48)
            } else {
                Button("Prepare secure sign-in") { Task { await membership.prepareSignIn() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(membership.loading)
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func feature(_ text: String) -> some View {
        Label {
            Text(text).font(.subheadline)
        } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
        }
    }
}
