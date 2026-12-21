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

import eRpResources
import SwiftUI

public struct ProfilePictureView: View {
    public let image: ProfilePicture?
    public let userImageData: Data?
    public let color: ProfileColor?
    public let connection: ProfileConnectionStatus?
    public let style: ProfilePictureView.Style
    public var isBorderOn = false
    public let action: () -> Void

    public init(
        image: ProfilePicture?,
        userImageData: Data?,
        color: ProfileColor?,
        connection: ProfileConnectionStatus?,
        style: ProfilePictureView.Style,
        isBorderOn: Bool = false,
        action: @escaping () -> Void
    ) {
        self.image = image
        self.userImageData = userImageData
        self.color = color
        self.connection = connection
        self.style = style
        self.isBorderOn = isBorderOn
        self.action = action
    }

    public enum Style {
        case xxLarge
        case large
        case small

        public var size: CGFloat {
            switch self {
            case .xxLarge: return 152
            case .large: return 96
            case .small: return 40
            }
        }

        public var imageSize: CGFloat {
            switch self {
            case .xxLarge: return 108
            case .large: return 54
            case .small: return 20
            }
        }

        public var paddingLeading: CGFloat {
            switch self {
            case .xxLarge: return 16
            case .large: return 16
            case .small: return 0
            }
        }

        public var statusSize: CGFloat {
            switch self {
            case .xxLarge: return 52
            case .large: return 40
            case .small: return 28
            }
        }

        public var statusImageSize: CGFloat {
            switch self {
            case .xxLarge: return 20
            case .large: return 16
            case .small: return 12
            }
        }
    }

    public var connectionStatusImage: Image? {
        switch connection {
        case .none, .never:
            return nil
        case .connected:
            return Image(systemName: SFSymbolName.checkmark)
        case .disconnected:
            return Image(systemName: SFSymbolName.cross)
        }
    }

    public var connectionStatusText: Text? {
        switch connection {
        case .none, .never:
            return nil
        case .connected:
            return Text(L10n.mainTxtLoggedInState).foregroundColor(Colors.secondary700)
        case .disconnected:
            return Text(L10n.mainTxtLoggedOutState).foregroundColor(Colors.systemGray)
        }
    }

    public var body: some View {
        HStack {
            ZStack(alignment: .bottomTrailing) {
                Button {
                    action()
                } label: {
                    Group {
                        if let userImageData, !userImageData.isEmpty {
                            Image(uiImage: UIImage(data: userImageData) ?? UIImage())
                                .resizable()
                                .scaledToFill()
                                .clipShape(Circle())
                        } else if let image = image?.description, !image.name.isEmpty {
                            Image(asset: image)
                                .resizable()
                                .scaledToFill()
                                .clipShape(Circle())
                        } else {
                            Image(systemName: SFSymbolName.camera)
                                .font(Font.headline.weight(.bold))
                                .foregroundColor(Colors.systemLabelSecondary)
                        }
                    }
                    .frame(width: style.size, height: style.size, alignment: .center)
                    .background(Circle().fill(color?.background ?? Colors.secondary))
                    .border(
                        color?.border ?? Colors.systemGray5,
                        width: isBorderOn ? 4 : 0,
                        cornerRadius: style.size * 0.5
                    )
                    .foregroundColor(Colors.systemLabelSecondary)
                    .padding(.vertical, 8)
                    .padding(.trailing, 16)
                    .padding(.leading, style.paddingLeading)
                    .accessibilityIdentifier(A11y.mainScreen.erxBtnProfile)
                }
                .accessibilityLabel(L10n.mainBtnProfileSmall)

                if let connectionStatusImage {
                    let isConnected = connection == .connected
                    connectionStatusImage
                        .font(.system(size: style.statusImageSize).weight(.bold))
                        .frame(width: style.statusSize, height: style.statusSize, alignment: .center)
                        .foregroundColor(isConnected ? Colors.secondary700 : Colors.systemGray)
                        .background(Circle().fill(isConnected ? Colors.secondary200 : Colors.secondary))
                        .border(Colors.systemBackground, width: 4, cornerRadius: 999)
                        .accessibilityIdentifier(A11y.mainScreen.erxImgProfileStatus)
                        .accessibilityLabel(isConnected ? L10n.mainTxtProfileStatusOnline : L10n
                            .mainTxtProfileStatusOffline)
                        .accessibilityHidden(style != .large)
                }
            }
            if let connectionStatusText, style == .small {
                connectionStatusText.multilineTextAlignment(.leading)
            }
        }
    }
}

struct ProfilePictureView_Previews: PreviewProvider {
    static var previews: some View {
        VStack(alignment: .leading) {
            ProfilePictureView(
                image: ProfilePicture.none,
                userImageData: nil,
                color: .blue,
                connection: .connected,
                style: .small,
                isBorderOn: true
            ) {}
            ProfilePictureView(
                image: .boyWithCard,
                userImageData: nil,
                color: .green,
                connection: .disconnected,
                style: .large
            ) {}
            ProfilePictureView(
                image: .doctorFemale,
                userImageData: nil,
                color: .yellow,
                connection: .never,
                style: .large
            ) {}
            ProfilePictureView(
                image: nil,
                userImageData: nil,
                color: .grey,
                connection: .never,
                style: .large,
                isBorderOn: true
            ) {}
            ProfilePictureView(
                image: nil,
                userImageData: nil,
                color: .grey,
                connection: .never,
                style: .xxLarge,
                isBorderOn: true
            ) {}
        }
        .background(Colors.backgroundSecondary.opacity(0.5))
    }
}
