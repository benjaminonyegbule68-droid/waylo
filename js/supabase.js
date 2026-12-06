/* =========================================================
   WAYLO — SUPABASE CLIENT
   File: js/supabase.js
   Version: 1.0.0

   Purpose:
   - Connect Waylo to Supabase
   - Provide a shared database client
   - Support authentication and sessions
   - Provide a foundation for Realtime features

   SECURITY:
   Never put the Supabase service_role key here.
========================================================= */


/* =========================================================
   1. IMPORT SUPABASE CLIENT
========================================================= */

import { createClient } from
    "https://esm.sh/@supabase/supabase-js@2";


/* =========================================================
   2. SUPABASE PROJECT CONFIGURATION
========================================================= */

// Replace these placeholders with your actual
// Supabase project credentials.

const SUPABASE_URL = "https://acvabshqydflcaoliljy.supabase.co";

const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_0Qc_2vBkrmY_fCVxWbPrLw_ygIPnEeG";

/* =========================================================
   3. CONFIGURATION VALIDATION
========================================================= */

function validateConfiguration() {

    if (
        SUPABASE_URL.includes("YOUR-PROJECT-ID") ||
        SUPABASE_PUBLISHABLE_KEY.includes(
            "YOUR-SUPABASE-PUBLISHABLE-KEY"
        )
    ) {
        throw new Error(
            "[Waylo] Supabase credentials have not been configured."
        );
    }

    if (!SUPABASE_URL.startsWith("https://")) {
        throw new Error(
            "[Waylo] Invalid Supabase project URL."
        );
    }

    if (!SUPABASE_PUBLISHABLE_KEY.trim()) {
        throw new Error(
            "[Waylo] Supabase publishable key is missing."
        );
    }
}

validateConfiguration();


/* =========================================================
   4. CREATE SUPABASE CLIENT
========================================================= */

export const supabase = createClient(
    SUPABASE_URL,
    SUPABASE_PUBLISHABLE_KEY,

    {
        auth: {
            autoRefreshToken: true,
            persistSession: true,
            detectSessionInUrl: true
        },

        db: {
            schema: "public"
        },

        realtime: {
            params: {
                eventsPerSecond: 10
            }
        },

        global: {
            headers: {
                "x-client-info": "waylo-web/1.0.0"
            }
        }
    }
);


/* =========================================================
   5. AUTHENTICATION HELPERS
========================================================= */

/**
 * Get the currently authenticated user.
 */

export async function getCurrentUser() {

    const { data, error } =
        await supabase.auth.getUser();

    if (error) {
        throw error;
    }

    return data.user;
}


/**
 * Get the current session.
 */

export async function getCurrentSession() {

    const { data, error } =
        await supabase.auth.getSession();

    if (error) {
        throw error;
    }

    return data.session;
}


/**
 * Sign out the current user.
 */

export async function signOutUser() {

    const { error } =
        await supabase.auth.signOut();

    if (error) {
        throw error;
    }

    return true;
}


/* =========================================================
   6. AUTHENTICATION STATE LISTENER
========================================================= */

/**
 * Listen for authentication changes.
 *
 * Examples:
 * - SIGNED_IN
 * - SIGNED_OUT
 * - TOKEN_REFRESHED
 * - USER_UPDATED
 */

export function onAuthStateChange(callback) {

    if (typeof callback !== "function") {
        throw new TypeError(
            "[Waylo] Authentication callback must be a function."
        );
    }

    return supabase.auth.onAuthStateChange(
        (event, session) => {

            callback({
                event,
                session,
                user: session?.user ?? null
            });

        }
    );
}


/* =========================================================
   7. CONNECTION TEST
========================================================= */

/**
 * Checks whether the Supabase project is reachable.
 *
 * This checks the public project endpoint.
 * It does NOT verify database permissions,
 * authentication or table availability.
 */

export async function testSupabaseConnection() {

    try {

        const response = await fetch(
            `${SUPABASE_URL}/auth/v1/health`,
            {
                method: "GET",
                headers: {
                    "apikey": SUPABASE_PUBLISHABLE_KEY
                }
            }
        );

        if (!response.ok) {
            throw new Error(
                `Supabase returned HTTP ${response.status}`
            );
        }

        return {
            success: true,
            message: "Supabase project is reachable."
        };

    } catch (error) {

        console.error(
            "[Waylo] Supabase connection test failed:",
            error
        );

        return {
            success: false,
            message: "Unable to reach Supabase.",
            error: error.message
        };

    }
}


/* =========================================================
   8. EXPORT DEFAULT CLIENT
========================================================= */

export default supabase;


/* =========================================================
   END OF WAYLO SUPABASE CLIENT
========================================================= */
