import Carbon

/// 系统“安全输入”（Secure Input）状态。
/// 开启时任何合成按键都会被系统丢弃，且可能被密码框吞掉，必须跳过跳转并提示。
public enum SecureInput {
    public static var isEnabled: Bool {
        IsSecureEventInputEnabled()
    }
}
