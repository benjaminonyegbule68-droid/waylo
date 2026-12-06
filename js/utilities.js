/* =========================================================
   WAYLO — SHARED UTILITIES
   File: js/utilities.js
   Version: 1.0.0

   Purpose:
   - Currency formatting
   - Date and time formatting
   - Distance and duration formatting
   - Input validation
   - Nigerian phone number helpers
   - Safe browser storage
   - Text and HTML utilities
   - General reusable functions

   IMPORTANT:
   These are frontend utilities.
   They do not replace server-side validation.
========================================================= */


/* =========================================================
   1. CONFIGURATION
========================================================= */

export const WAYLO_CONFIG = Object.freeze({

    BRAND_NAME: "Waylo",

    DEFAULT_CURRENCY: "NGN",

    DEFAULT_LOCALE: "en-NG",

    DEFAULT_TIMEZONE: "Africa/Lagos",

    PHONE_COUNTRY_CODE: "+234",

    MAX_TEXT_LENGTH: 500

});


/* =========================================================
   2. CURRENCY UTILITIES
========================================================= */

/**
 * Format an amount in Nigerian Naira.
 *
 * Example:
 * formatCurrency(5000)
 * Returns: ₦5,000.00
 *
 * IMPORTANT:
 * The input is expressed in Naira, not kobo.
 */

export function formatCurrency(
    amount,
    currency = "NGN"
) {

    const value = Number(amount);

    if (!Number.isFinite(value)) {
        return "—";
    }

    return new Intl.NumberFormat("en-NG", {

        style: "currency",

        currency,

        minimumFractionDigits: 2,

        maximumFractionDigits: 2

    }).format(value);
}


/**
 * Format whole Naira without decimal places.
 */

export function formatWholeCurrency(amount) {

    const value = Number(amount);

    if (!Number.isFinite(value)) {
        return "—";
    }

    return new Intl.NumberFormat("en-NG", {

        style: "currency",

        currency: "NGN",

        minimumFractionDigits: 0,

        maximumFractionDigits: 0

    }).format(value);
}


/**
 * Convert Naira to integer kobo.
 *
 * Example:
 * nairaToKobo(1500) === 150000
 *
 * Always use integer kobo for financial records.
 */

export function nairaToKobo(amount) {

    const value = Number(amount);

    if (!Number.isFinite(value) || value < 0) {
        throw new TypeError(
            "Amount must be a valid non-negative number."
        );
    }

    const kobo = Math.round(value * 100);

    if (!Number.isSafeInteger(kobo)) {
        throw new RangeError(
            "Amount exceeds the safe integer range."
        );
    }

    return kobo;
}


/**
 * Convert integer kobo to Naira.
 */

export function koboToNaira(kobo) {

    if (
        !Number.isSafeInteger(kobo) ||
        kobo < 0
    ) {
        throw new TypeError(
            "Kobo amount must be a non-negative safe integer."
        );
    }

    return kobo / 100;
}


/* =========================================================
   3. DATE AND TIME UTILITIES
========================================================= */


/**
 * Format a date for display.
 */

export function formatDate(
    date,
    options = {}
) {

    const parsedDate = new Date(date);

    if (Number.isNaN(parsedDate.getTime())) {
        return "Invalid date";
    }

    return new Intl.DateTimeFormat("en-NG", {

        day: "numeric",

        month: "short",

        year: "numeric",

        timeZone: "Africa/Lagos",

        ...options

    }).format(parsedDate);
}


/**
 * Format date and time together.
 */

export function formatDateTime(date) {

    return formatDate(date, {

        hour: "2-digit",

        minute: "2-digit",

        hour12: true

    });
}


/**
 * Format time only.
 */

export function formatTime(date) {

    const parsedDate = new Date(date);

    if (Number.isNaN(parsedDate.getTime())) {
        return "Invalid time";
    }

    return new Intl.DateTimeFormat("en-NG", {

        hour: "2-digit",

        minute: "2-digit",

        hour12: true,

        timeZone: "Africa/Lagos"

    }).format(parsedDate);
}


/**
 * Check whether a date is in the future.
 */

export function isFutureDate(date) {

    const parsedDate = new Date(date);

    if (Number.isNaN(parsedDate.getTime())) {
        return false;
    }

    return parsedDate.getTime() > Date.now();
}


/**
 * Check whether a date is in the past.
 */

export function isPastDate(date) {

    const parsedDate = new Date(date);

    if (Number.isNaN(parsedDate.getTime())) {
        return false;
    }

    return parsedDate.getTime() < Date.now();
}


/* =========================================================
   4. DISTANCE UTILITIES
========================================================= */


/**
 * Format distance in metres or kilometres.
 *
 * Examples:
 * 450  -> 450 m
 * 1200 -> 1.2 km
 */

export function formatDistance(metres) {

    const distance = Number(metres);

    if (
        !Number.isFinite(distance) ||
        distance < 0
    ) {
        return "—";
    }

    if (distance < 1000) {
        return `${Math.round(distance)} m`;
    }

    return `${(distance / 1000).toFixed(1)} km`;
}


/**
 * Calculate straight-line distance between
 * two geographic coordinates.
 *
 * This uses the Haversine formula.
 *
 * IMPORTANT:
 * This is NOT road distance.
 * Actual fare calculations must use
 * a routing/maps provider.
 */

export function calculateStraightLineDistance(
    lat1,
    lon1,
    lat2,
    lon2
) {

    const coordinates = [
        lat1,
        lon1,
        lat2,
        lon2
    ].map(Number);

    if (
        coordinates.some(value => !Number.isFinite(value))
    ) {
        throw new TypeError(
            "All coordinates must be valid numbers."
        );
    }

    const [
        latitude1,
        longitude1,
        latitude2,
        longitude2
    ] = coordinates;

    if (
        Math.abs(latitude1) > 90 ||
        Math.abs(latitude2) > 90 ||
        Math.abs(longitude1) > 180 ||
        Math.abs(longitude2) > 180
    ) {
        throw new RangeError(
            "Coordinates are outside valid geographic ranges."
        );
    }

    const toRadians = degrees =>
        degrees * (Math.PI / 180);

    const earthRadius = 6371000;

    const differenceLatitude =
        toRadians(latitude2 - latitude1);

    const differenceLongitude =
        toRadians(longitude2 - longitude1);

    const a =
        Math.sin(differenceLatitude / 2) ** 2 +

        Math.cos(toRadians(latitude1)) *

        Math.cos(toRadians(latitude2)) *

        Math.sin(differenceLongitude / 2) ** 2;

    const centralAngle =
        2 * Math.atan2(
            Math.sqrt(a),
            Math.sqrt(1 - a)
        );

    return earthRadius * centralAngle;
}


/* =========================================================
   5. DURATION UTILITIES
========================================================= */


/**
 * Convert seconds into readable duration.
 *
 * Examples:
 * 120  -> 2 min
 * 3600 -> 1 hr
 */

export function formatDuration(seconds) {

    const value = Number(seconds);

    if (
        !Number.isFinite(value) ||
        value < 0
    ) {
        return "—";
    }

    const totalMinutes = Math.round(value / 60);

    if (totalMinutes < 1) {
        return "Less than 1 min";
    }

    if (totalMinutes < 60) {
        return `${totalMinutes} min`;
    }

    const hours = Math.floor(totalMinutes / 60);

    const minutes = totalMinutes % 60;

    if (minutes === 0) {
        return `${hours} hr`;
    }

    return `${hours} hr ${minutes} min`;
}


/* =========================================================
   6. INPUT VALIDATION
========================================================= */


/**
 * Basic email validation.
 *
 * Final verification should happen through
 * Supabase Auth.
 */

export function isValidEmail(email) {

    if (typeof email !== "string") {
        return false;
    }

    const value = email.trim();

    if (value.length > 254) {
        return false;
    }

    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);
}


/**
 * Check whether a value is empty.
 */

export function isEmpty(value) {

    return (
        value === null ||
        value === undefined ||
        String(value).trim().length === 0
    );
}


/**
 * Check whether a password meets
 * basic frontend requirements.
 *
 * Actual password authentication
 * is handled by Supabase.
 */

export function validatePassword(password) {

    if (typeof password !== "string") {
        return {
            valid: false,
            message: "Enter a valid password."
        };
    }

    if (password.length < 8) {
        return {
            valid: false,
            message: "Password must contain at least 8 characters."
        };
    }

    if (password.length > 128) {
        return {
            valid: false,
            message: "Password is too long."
        };
    }

    return {
        valid: true,
        message: "Password meets the basic requirements."
    };
}


/**
 * Validate a Nigerian mobile number.
 *
 * Accepts:
 * 08012345678
 * 8012345678
 * +2348012345678
 * 2348012345678
 */

export function isValidNigerianPhone(phone) {

    if (typeof phone !== "string") {
        return false;
    }

    const cleaned = phone.replace(/[\s()-]/g, "");

    return /^(?:\+234|234|0)?[789][01]\d{8}$/.test(
        cleaned
    );
}


/**
 * Normalize a Nigerian phone number
 * into international +234 format.
 */

export function normalizeNigerianPhone(phone) {

    if (!isValidNigerianPhone(phone)) {
        throw new TypeError(
            "Enter a valid Nigerian mobile number."
        );
    }

    let number = phone.replace(/[\s()-]/g, "");

    if (number.startsWith("+234")) {
        return number;
    }

    if (number.startsWith("234")) {
        return `+${number}`;
    }

    if (number.startsWith("0")) {
        number = number.slice(1);
    }

    return `+234${number}`;
}


/**
 * Clamp a number between a minimum
 * and maximum value.
 */

export function clamp(
    value,
    minimum,
    maximum
) {

    const number = Number(value);

    if (
        !Number.isFinite(number) ||
        !Number.isFinite(minimum) ||
        !Number.isFinite(maximum) ||
        minimum > maximum
    ) {
        throw new TypeError(
            "Invalid clamp arguments."
        );
    }

    return Math.min(
        Math.max(number, minimum),
        maximum
    );
}


/* =========================================================
   7. TEXT UTILITIES
========================================================= */


/**
 * Capitalize the first letter.
 */

export function capitalize(value) {

    if (typeof value !== "string") {
        return "";
    }

    const text = value.trim();

    if (!text) {
        return "";
    }

    return (
        text.charAt(0).toUpperCase() +
        text.slice(1)
    );
}


/**
 * Convert a name into initials.
 *
 * Example:
 * Benjamin Onyegbule -> BO
 */

export function getInitials(name) {

    if (typeof name !== "string") {
        return "";
    }

    return name
        .trim()
        .split(/\s+/)
        .filter(Boolean)
        .slice(0, 2)
        .map(part => part.charAt(0).toUpperCase())
        .join("");
}


/**
 * Truncate long text.
 */

export function truncateText(
    value,
    maximumLength = 100
) {

    if (typeof value !== "string") {
        return "";
    }

    if (
        !Number.isInteger(maximumLength) ||
        maximumLength < 1
    ) {
        throw new TypeError(
            "Maximum length must be a positive integer."
        );
    }

    const text = value.trim();

    if (text.length <= maximumLength) {
        return text;
    }

    return `${text.slice(0, maximumLength).trimEnd()}...`;
}


/**
 * Escape HTML special characters.
 *
 * Useful when displaying untrusted text
 * inside HTML.
 */

export function escapeHTML(value) {

    return String(value).replace(
        /[&<>"']/g,
        character => {

            const entities = {

                "&": "&amp;",

                "<": "&lt;",

                ">": "&gt;",

                '"': "&quot;",

                "'": "&#39;"

            };

            return entities[character];

        }
    );
}


/* =========================================================
   8. BROWSER STORAGE UTILITIES
========================================================= */


/**
 * Safely save JSON data to localStorage.
 *
 * Do not use localStorage for:
 * - Passwords
 * - Secret API keys
 * - Payment credentials
 * - Sensitive identity documents
 */

export function saveLocalData(key, value) {

    try {

        localStorage.setItem(
            key,
            JSON.stringify(value)
        );

        return true;

    } catch (error) {

        console.error(
            "[Waylo] Unable to save local data:",
            error
        );

        return false;

    }
}


/**
 * Safely retrieve JSON data.
 */

export function getLocalData(key, fallback = null) {

    try {

        const stored = localStorage.getItem(key);

        if (stored === null) {
            return fallback;
        }

        return JSON.parse(stored);

    } catch (error) {

        console.error(
            "[Waylo] Unable to read local data:",
            error
        );

        return fallback;

    }
}


/**
 * Remove a localStorage entry.
 */

export function removeLocalData(key) {

    try {

        localStorage.removeItem(key);

        return true;

    } catch (error) {

        console.error(
            "[Waylo] Unable to remove local data:",
            error
        );

        return false;

    }
}


/* =========================================================
   9. GENERAL JAVASCRIPT UTILITIES
========================================================= */


/**
 * Debounce a function.
 *
 * Useful for:
 * - Search inputs
 * - Location search
 * - Form validation
 */

export function debounce(callback, delay = 300) {

    if (typeof callback !== "function") {
        throw new TypeError(
            "Debounce requires a function."
        );
    }

    let timer;

    return function (...args) {

        clearTimeout(timer);

        timer = setTimeout(() => {

            callback.apply(this, args);

        }, delay);

    };

}


/**
 * Wait for a specified duration.
 *
 * Example:
 * await sleep(1000);
 */

export function sleep(milliseconds) {

    const duration = Number(milliseconds);

    if (
        !Number.isFinite(duration) ||
        duration < 0
    ) {
        return Promise.reject(
            new TypeError("Invalid sleep duration.")
        );
    }

    return new Promise(resolve => {

        setTimeout(resolve, duration);

    });

}


/**
 * Generate a non-sensitive request identifier.
 *
 * This is for client-side correlation and debugging.
 * It is NOT an authentication token, ride ID,
 * payment reference or security credential.
 */

export function createRequestId() {

    if (
        globalThis.crypto &&
        typeof globalThis.crypto.randomUUID === "function"
    ) {
        return globalThis.crypto.randomUUID();
    }

    throw new Error(
        "Secure UUID generation is unavailable in this browser."
    );
}


/**
 * Copy text to the clipboard.
 */

export async function copyToClipboard(value) {

    if (
        !navigator.clipboard ||
        !window.isSecureContext
    ) {
        throw new Error(
            "Clipboard access requires a secure browser context."
        );
    }

    await navigator.clipboard.writeText(
        String(value)
    );

    return true;
}


/* =========================================================
   10. ERROR UTILITIES
========================================================= */


/**
 * Return a user-friendly generic error message.
 *
 * Avoid displaying raw database or server errors
 * to passengers and drivers.
 */

export function getFriendlyErrorMessage(error) {

    if (!error) {
        return "Something went wrong. Please try again.";
    }

    const code = error.code;

    const messages = {

        "invalid_credentials":
            "Your email or password is incorrect.",

        "email_not_confirmed":
            "Please verify your email address.",

        "user_already_exists":
            "An account with these details already exists.",

        "over_request_rate_limit":
            "Too many attempts. Please wait before trying again.",

        "network_error":
            "Check your internet connection and try again."

    };

    if (code && messages[code]) {
        return messages[code];
    }

    return "Something went wrong. Please try again.";
}


/* =========================================================
   11. DEVELOPMENT HELPERS
========================================================= */


/**
 * Development-only logging.
 *
 * Avoid logging passwords, tokens,
 * payment details or personal documents.
 */

export function wayloLog(message, data = null) {

    if (!import.meta.env?.DEV) {
        return;
    }

    if (data !== null) {

        console.log(
            `[Waylo] ${message}`,
            data
        );

    } else {

        console.log(
            `[Waylo] ${message}`
        );

    }

}


/* =========================================================
   END OF WAYLO UTILITIES
========================================================= */
