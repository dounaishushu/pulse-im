package com.pulseim.android;

import java.util.Locale;

/** Normalize legacy picker values without rewriting unchanged historical fields. */
final class ProfileFieldPolicy {
    static String version(String value) {
        try {
            long number = Long.parseLong(value);
            if (number > 0 && Long.toString(number).equals(value)) return value;
        } catch (NumberFormatException ignored) { }
        throw new IllegalArgumentException("资料版本无效，请重新打开个人信息");
    }

    static String gender(String value) {
        switch (value.trim().toLowerCase(Locale.ROOT)) {
            case "male": case "男": return "male";
            case "female": case "女": return "female";
            case "": case "unspecified": case "保密": return "unspecified";
            default: throw new IllegalArgumentException("请选择男、女或保密后重试");
        }
    }

    static String changed(String field, String value, String current) {
        if (field.equals("account")) value = value.trim().toLowerCase(Locale.ROOT);
        if (field.equals("gender")) value = gender(value);
        if (field.equals("account") ? value.equalsIgnoreCase(current) : value.equals(current)) return null;
        int length = value.codePointCount(0, value.length());
        if (field.equals("nickname") && (length < 2 || length > 32 || value.trim().isEmpty() || value.indexOf(0) >= 0))
            throw new IllegalArgumentException("昵称需要2到32个字符");
        if (field.equals("bio") && (length > 70 || value.indexOf(0) >= 0))
            throw new IllegalArgumentException("个人简介不能超过70个字符");
        if (field.equals("account") && !value.matches("[a-z0-9_]{2,32}"))
            throw new IllegalArgumentException("账号需要2到32位字母、数字或下划线");
        return value;
    }
}
