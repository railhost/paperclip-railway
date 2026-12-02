// Applies Paperclip's database migrations, then creates the first instance admin
// from ADMIN_EMAIL and ADMIN_PASSWORD. Upstream lets the first person who signs
// up claim a fresh instance from the browser; with an admin in place before the
// server starts, that claim is closed.
//
// Runs on every start and does nothing once an admin exists: after that, people
// change their password in the app. Exits 3 when there is no admin and the
// variables are missing, so the entrypoint can close signup.
import { randomBytes } from "node:crypto";
import { eq } from "drizzle-orm";
import { hashPassword } from "better-auth/crypto";
import {
  applyPendingMigrations,
  authAccounts,
  authUsers,
  createDb,
  inspectMigrations,
  instanceUserRoles,
} from "@paperclipai/db";

const log = (msg: string) => console.log(`[railway-entrypoint] ${msg}`);

// Better Auth's own id shape: 32 letters and digits.
function newId() {
  const chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
  return Array.from(randomBytes(32), (b) => chars[b % chars.length]).join("");
}

const url = process.env.DATABASE_URL!;
const email = (process.env.ADMIN_EMAIL ?? "").trim().toLowerCase();
const password = process.env.ADMIN_PASSWORD ?? "";

const state = await inspectMigrations(url);
if (state.status !== "upToDate") {
  log(`Applying ${state.pendingMigrations.length} database migration(s)`);
  await applyPendingMigrations(url);
}

const db = createDb(url);
let code = 0;
try {
  const admins = await db
    .select({ userId: instanceUserRoles.userId })
    .from(instanceUserRoles)
    .where(eq(instanceUserRoles.role, "instance_admin"));

  if (admins.length > 0) {
    log("An admin exists; ADMIN_EMAIL and ADMIN_PASSWORD are not used.");
  } else if (!email.includes("@") || password.length < 8) {
    log(
      "WARNING: no admin yet, and ADMIN_EMAIL is not an email or ADMIN_PASSWORD has fewer than 8 " +
        "characters. Signup is closed until you set both and redeploy.",
    );
    code = 3;
  } else {
    const hash = await hashPassword(password);
    await db.transaction(async (tx) => {
      const now = new Date();
      let user = (await tx.select().from(authUsers).where(eq(authUsers.email, email)))[0];
      if (!user) {
        const id = newId();
        const name = email.split("@")[0]!;
        [user] = await tx
          .insert(authUsers)
          .values({ id, name, email, emailVerified: true, createdAt: now, updatedAt: now })
          .returning();
        await tx.insert(authAccounts).values({
          id: newId(),
          issuer: "local:credential",
          accountId: id,
          providerId: "credential",
          userId: id,
          password: hash,
          createdAt: now,
          updatedAt: now,
        });
      }
      await tx.insert(instanceUserRoles).values({ userId: user!.id, role: "instance_admin" });
    });
    log(`Created the admin user ${email}.`);
  }
} finally {
  await db.$client.end({ timeout: 5 });
}
process.exit(code);
