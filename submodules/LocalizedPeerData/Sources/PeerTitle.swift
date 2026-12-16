import Foundation
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
//import PhoneNumberFormat

public extension EnginePeer {
    var compactDisplayTitle: String {
        let title: String
        switch self {
        case let .user(user):
            if let firstName = user.firstName, !firstName.isEmpty {
                title = firstName
            } else if let lastName = user.lastName, !lastName.isEmpty {
                title = lastName
            } else if let _ = user.phone {
                title = "" //formatPhoneNumber("+\(phone)")
            } else {
                title = "Deleted Account"
            }
        case let .legacyGroup(group):
            title = group.title
        case let .channel(channel):
            title = channel.title
        case let .community(community):
            title = community.title
        case .secretChat:
            title = ""
        }
        return IsogramTextNormalizer.normalize(title)
    }

    func displayTitle(strings: PresentationStrings, displayOrder: PresentationPersonNameOrder) -> String {
        let title: String
        switch self {
        case let .user(user):
            if user.id.isReplies {
                title = strings.DialogList_Replies
            } else if let firstName = user.firstName, !firstName.isEmpty {
                if let lastName = user.lastName, !lastName.isEmpty {
                    switch displayOrder {
                    case .firstLast:
                        title = "\(firstName) \(lastName)"
                    case .lastFirst:
                        title = "\(lastName) \(firstName)"
                    }
                } else {
                    title = firstName
                }
            } else if let lastName = user.lastName, !lastName.isEmpty {
                title = lastName
            } else if let _ = user.phone {
                title = "" //formatPhoneNumber("+\(phone)")
            } else {
                title = strings.User_DeletedAccount
            }
        case let .legacyGroup(group):
            title = group.title
        case let .channel(channel):
            title = channel.title
        case let .community(community):
            title = community.title
        case .secretChat:
            title = ""
        }
        return IsogramTextNormalizer.normalize(title)
    }
}

public extension EnginePeer.IndexName {
    func isLessThan(other: EnginePeer.IndexName, ordering: PresentationPersonNameOrder) -> ComparisonResult {
        switch self {
        case let .title(lhsTitle, _):
            let rhsString: String
            switch other {
            case let .title(title, _):
                rhsString = title
            case let .personName(first, last, _, _):
                switch ordering {
                case .firstLast:
                    if first.isEmpty {
                        rhsString = last
                    } else {
                        rhsString = first + last
                    }
                case .lastFirst:
                    if last.isEmpty {
                        rhsString = first
                    } else {
                        rhsString = last + first
                    }
                }
            }
            return lhsTitle.caseInsensitiveCompare(rhsString)
        case let .personName(lhsFirst, lhsLast, _, _):
            let lhsString: String
            switch ordering {
            case .firstLast:
                if lhsFirst.isEmpty {
                    lhsString = lhsLast
                } else {
                    lhsString = lhsFirst + lhsLast
                }
            case .lastFirst:
                if lhsLast.isEmpty {
                    lhsString = lhsFirst
                } else {
                    lhsString = lhsLast + lhsFirst
                }
            }
            let rhsString: String
            switch other {
            case let .title(title, _):
                rhsString = title
            case let .personName(first, last, _, _):
                switch ordering {
                case .firstLast:
                    if first.isEmpty {
                        rhsString = last
                    } else {
                        rhsString = first + last
                    }
                case .lastFirst:
                    if last.isEmpty {
                        rhsString = first
                    } else {
                        rhsString = last + first
                    }
                }
            }
            return lhsString.caseInsensitiveCompare(rhsString)
        }
    }
}
