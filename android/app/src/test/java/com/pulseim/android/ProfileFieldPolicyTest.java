package com.pulseim.android;

import org.junit.Test;
import static org.junit.Assert.*;

public class ProfileFieldPolicyTest {
    @Test public void genderPickerValuesUseTheGoEnum() {
        assertEquals("male", ProfileFieldPolicy.gender("男"));
        assertEquals("female", ProfileFieldPolicy.gender("女"));
        assertEquals("unspecified", ProfileFieldPolicy.gender("保密"));
        assertEquals("unspecified", ProfileFieldPolicy.gender(""));
        assertEquals("female", ProfileFieldPolicy.gender(" FEMALE "));
        assertEquals("male", ProfileFieldPolicy.gender("male"));
    }
    @Test public void changedGenderUsesCanonicalValuesAndUnchangedGenderIsOmitted() {
        assertEquals("female", ProfileFieldPolicy.changed("gender", "女", "male"));
        assertNull(ProfileFieldPolicy.changed("gender", "男", "male"));
        assertNull(ProfileFieldPolicy.changed("gender", "", "unspecified"));
    }
    @Test public void invalidGenderIsRejectedInsteadOfResetToUnspecified() {
        assertThrows(IllegalArgumentException.class, () -> ProfileFieldPolicy.gender("unknown"));
    }
    @Test public void historicalNicknameCannotBlockAnUnrelatedAvatarUpdate() {
        assertNull(ProfileFieldPolicy.changed("nickname", "猿", "猿"));
        String longName = new String(new char[40]).replace('\0', '长');
        assertNull(ProfileFieldPolicy.changed("nickname", longName, longName));
    }
    @Test public void changedNicknameMustSatisfyTheServerLengthAndBlankRules() {
        assertEquals("新昵称", ProfileFieldPolicy.changed("nickname", "新昵称", "原昵称"));
        for (String value : new String[]{"", "猿", "  ", new String(new char[33]).replace('\0', '长'), "新\0昵称"})
            assertThrows(IllegalArgumentException.class, () -> ProfileFieldPolicy.changed("nickname", value, "原昵称"));
    }
    @Test public void nicknameLimitCountsUnicodeCodePointsInsteadOfUtf16Units() {
        String emoji = "\uD83D\uDE00";
        assertThrows(IllegalArgumentException.class, () -> ProfileFieldPolicy.changed("nickname", emoji, "原昵称"));
        String value = emoji + "用户";
        assertEquals(value, ProfileFieldPolicy.changed("nickname", value, "原昵称"));
        String maximum = String.join("", java.util.Collections.nCopies(32, emoji));
        assertEquals(maximum, ProfileFieldPolicy.changed("nickname", maximum, "原昵称"));
    }
    @Test public void unchangedLegacyAccountIsNotRevalidatedOrRewritten() {
        assertNull(ProfileFieldPolicy.changed("account", "LEGACY.NAME", "legacy.name"));
        assertEquals("new_user", ProfileFieldPolicy.changed("account", " NEW_USER ", "legacy.name"));
        assertThrows(IllegalArgumentException.class, () -> ProfileFieldPolicy.changed("account", "new.name", "legacy.name"));
    }
    @Test public void onlyExplicitSignatureChangesAreReturnedAndClearingIsAllowed() {
        assertNull(ProfileFieldPolicy.changed("bio", "简介", "简介"));
        assertEquals("", ProfileFieldPolicy.changed("bio", "", "简介"));
        assertThrows(IllegalArgumentException.class, () -> ProfileFieldPolicy.changed("bio", new String(new char[71]).replace('\0', '长'), "简介"));
    }
    @Test public void unchangedBirthdayIsOmittedWithoutConsumingAChange() {
        assertNull(ProfileFieldPolicy.changed("birthday", "2000-01-02", "2000-01-02"));
        assertEquals("2000-02-03", ProfileFieldPolicy.changed("birthday", "2000-02-03", "2000-01-02"));
    }
    @Test public void profileVersionRetainsAnExactPositiveInt64String() {
        assertEquals("3", ProfileFieldPolicy.version("3"));
        assertEquals("9223372036854775807", ProfileFieldPolicy.version("9223372036854775807"));
    }
    @Test public void invalidOrRoundedVersionsCannotBeSent() {
        for (String value : new String[]{"0", "-1", "01", "+1", " 1", "1.0", "9223372036854775808", ""})
            assertThrows(IllegalArgumentException.class, () -> ProfileFieldPolicy.version(value));
    }
}
