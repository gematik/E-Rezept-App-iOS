//
//  Copyright (Change Date see Readme), gematik GmbH
//
//  Licensed under the EUPL, Version 1.2 or - as soon they will be approved by the
//  European Commission – subsequent versions of the EUPL (the "Licence").
//  You may not use this work except in compliance with the Licence.
//
//  You find a copy of the Licence in the "Licence" file or at
//  https://joinup.ec.europa.eu/collection/eupl/eupl-text-eupl-12
//
//  Unless required by applicable law or agreed to in writing,
//  software distributed under the Licence is distributed on an "AS IS" basis,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either expressed or implied.
//  In case of changes by gematik find details in the "Readme" file.
//
//  See the Licence for the specific language governing permissions and limitations under the Licence.
//
//  *******
//
// For additional notes and disclaimer from gematik and in case of changes by gematik find details in the "Readme" file.
//

import ComposableArchitecture
import DeviceKit
import eRpStyleKit
import Settings
import SwiftUI
import UIKit

struct ReportBarrierView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.stgRbrTxtTitle)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)

                    Text(L10n.stgRbrTxtDescription)
                        .font(.footnote)
                        .foregroundColor(Colors.systemLabelSecondary)
                        .padding(.bottom, 32)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.stgRbrTxtHeaderReport)
                            .font(.title3.bold())
                            .accessibilityAddTraits(.isHeader)

                        ReportBarrierRow(symbolName: SFSymbolName.checkmark, color: Colors.secondary700) {
                            Text(L10n.stgRbrTxtReportItem1)
                        }
                        ReportBarrierRow(symbolName: SFSymbolName.checkmark, color: Colors.secondary700) {
                            Text(L10n.stgRbrTxtReportItem2)
                        }
                        ReportBarrierRow(symbolName: SFSymbolName.checkmark, color: Colors.secondary700) {
                            Text(L10n.stgRbrTxtReportItem3)
                        }
                    }
                    .padding(.bottom, 32)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.stgRbrTxtHeaderNoReport)
                            .font(.title3.bold())
                            .accessibilityAddTraits(.isHeader)

                        ReportBarrierRow(symbolName: SFSymbolName.crossIconPlain, color: Colors.red700) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.stgRbrTxtNoReportItem1Title)
                                Text(L10n.stgRbrTxtNoReportItem1Description)
                                    .font(.caption)
                                    .foregroundColor(Colors.systemLabelSecondary)
                            }
                        }
                        ReportBarrierRow(symbolName: SFSymbolName.crossIconPlain, color: Colors.red700) {
                            Text(L10n.stgRbrTxtNoReportItem2)
                        }
                    }
                    .padding(.bottom, 32)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.stgRbrTxtHeaderHowTo)
                            .font(.title3.bold())
                            .accessibilityAddTraits(.isHeader)

                        ReportBarrierRow(symbolName: SFSymbolName.checkmark, color: Colors.secondary700) {
                            Text(L10n.stgRbrTxtHowToItem1)
                        }
                        ReportBarrierRow(symbolName: SFSymbolName.checkmark, color: Colors.secondary700) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.stgRbrTxtHowToItem2Title)
                                Text(L10n.stgRbrTxtHowToItem2Description)
                                    .font(.caption)
                                    .foregroundColor(Colors.systemLabelSecondary)
                            }
                        }
                        ReportBarrierRow(symbolName: SFSymbolName.checkmark, color: Colors.secondary700) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.stgRbrTxtHowToItem3Title)
                                Text(L10n.stgRbrTxtHowToItem3Description)
                                    .font(.caption)
                                    .foregroundColor(Colors.systemLabelSecondary)
                            }
                        }
                        ReportBarrierRow(symbolName: SFSymbolName.checkmark, color: Colors.secondary700) {
                            Text(L10n.stgRbrTxtHowToItem4)
                        }
                    }

                    ReportBarrierHintBox()
                        .padding(.top, 32)
                }
                .padding()
            }

            GreyDivider()

            Button(action: sendReport) {
                Label(L10n.stgRbrBtnReport)
            }
            .buttonStyle(.primary)
            .padding()
        }
        .navigationTitle(L10n.stgRbrTxtTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sendReport() {
        guard let url = reportMailUrl(),
              UIApplication.shared.canOpenURL(url) else { return }
        UIApplication.shared.open(url)
    }

    private func reportMailUrl() -> URL? {
        var urlComponents = URLComponents(string: "mailto:\(L10n.stgConFbkMail.text)")
        urlComponents?.queryItems = [
            URLQueryItem(name: "subject", value: L10n.stgRbrTxtMailSubject.text),
            URLQueryItem(name: "body", value: mailBody),
        ]
        return urlComponents?.url
    }

    private var mailBody: String {
        """
        Liebes App-Team,

        ich habe folgende Barriere:




        Vom System übertragene Daten:
        Betriebssystem: \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)
        Modell: \(Device.current.safeDescription)
        App Version: \(AppVersion.current.productVersion) (\(AppVersion.current.buildHash))
        DarkMode: \(colorScheme == .dark ? "An" : "Aus")
        Vergrößerte Schrift: \(dynamicTypeSize > .large ? "An" : "Aus")
        TalkBack/VoiceOver: \(UIAccessibility.isVoiceOverRunning ? "An" : "Aus")
        """
    }
}

/// A single checklist row consisting of a colored SF Symbol followed by arbitrary text content.
private struct ReportBarrierRow<Content: View>: View {
    let symbolName: String
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbolName)
                .font(.body.weight(.semibold))
                .foregroundColor(color)
                .padding(.top, 2)
                .accessibilityHidden(true)
            content
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ReportBarrierHintBox: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.stgRbrTxtHintTitle)
                .font(.subheadline.weight(.semibold))
            Text(L10n.stgRbrTxtHintDescription)
                .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Colors.systemBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Colors.primary500, lineWidth: 0.5)
                )
        )
        .shadow(color: Color.black.opacity(0.08), radius: 3, x: 0, y: 2)
    }
}

#Preview {
    NavigationStack {
        ReportBarrierView()
    }
}
