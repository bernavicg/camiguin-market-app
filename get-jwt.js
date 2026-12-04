const endpoint = "https://sgp.cloud.appwrite.io/v1"; // O imong custom Appwrite endpoint
const projectId = "6b1155dc0036000f2be2"; // ILISI NI

async function getToken() {
    try {
        // 1. Login gamit ang fetch aron makuha ang exact session cookie
        const loginRes = await fetch(`${endpoint}/account/sessions/email`, {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                "X-Appwrite-Project": projectId
            },
            body: JSON.stringify({
                email: "bernavicg1@yahoo.com", // ILISI NI
                password: "Panzergamo1"       // ILISI NI
            })
        });

        const loginData = await loginRes.json();
        if (!loginRes.ok) {
            throw new Error(loginData.message || "Napakyas ang pag-login");
        }

        // Kuhaa ang session cookie gikan sa response headers
        const rawCookie = loginRes.headers.get("set-cookie");
        const sessionCookie = rawCookie ? rawCookie.split(";")[0] : `a_session_${projectId}=${loginData.secret}`;

        // 2. Gamita ang cookie sa pag-generate og JWT
        const jwtRes = await fetch(`${endpoint}/account/jwt`, {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                "X-Appwrite-Project": projectId,
                "Cookie": sessionCookie
            }
        });

        const jwtData = await jwtRes.json();
        if (!jwtRes.ok) {
            throw new Error(jwtData.message || "Napakyas sa pagkuha og JWT");
        }

        console.log("Imong JWT:\n", jwtData.jwt);
    } catch (error) {
        console.error("Error:", error.message);
    }
}

getToken();