-- AlterTable
ALTER TABLE "events" ADD COLUMN "recurrenceRule" TEXT;

-- CreateTable
CREATE TABLE "event_instance_results" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "userId" TEXT NOT NULL,
    "eventId" TEXT NOT NULL,
    "instanceStartAt" DATETIME NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'PENDING',
    "actualMinutes" INTEGER,
    "note" TEXT,
    "createdAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" DATETIME NOT NULL,
    CONSTRAINT "event_instance_results_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users" ("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "event_instance_results_eventId_fkey" FOREIGN KEY ("eventId") REFERENCES "events" ("id") ON DELETE CASCADE ON UPDATE CASCADE
);

-- CreateTable
CREATE TABLE "daily_reviews" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "userId" TEXT NOT NULL,
    "localDate" DATETIME NOT NULL,
    "plannedCount" INTEGER NOT NULL DEFAULT 0,
    "completedCount" INTEGER NOT NULL DEFAULT 0,
    "unfinishedCount" INTEGER NOT NULL DEFAULT 0,
    "deferredCount" INTEGER NOT NULL DEFAULT 0,
    "estimatedMinutes" INTEGER NOT NULL DEFAULT 0,
    "actualMinutes" INTEGER NOT NULL DEFAULT 0,
    "actualTimeBasis" TEXT NOT NULL DEFAULT 'CONFIRMED_EVENT_DURATION_FALLBACK',
    "nextDayFirstTask" TEXT,
    "advice" TEXT NOT NULL DEFAULT '',
    "suggestions" JSONB NOT NULL,
    "source" TEXT NOT NULL DEFAULT 'RULE',
    "generatedAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "aiSummary" TEXT,
    "createdAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" DATETIME NOT NULL,
    "deletedAt" DATETIME,
    CONSTRAINT "daily_reviews_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users" ("id") ON DELETE CASCADE ON UPDATE CASCADE
);

-- CreateTable
CREATE TABLE "adjustment_records" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "userId" TEXT NOT NULL,
    "reviewId" TEXT NOT NULL,
    "action" TEXT NOT NULL,
    "targetId" TEXT,
    "before" JSONB NOT NULL,
    "after" JSONB NOT NULL,
    "undoBefore" JSONB,
    "undoAfter" JSONB,
    "appliedAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "undoneAt" DATETIME,
    "createdAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" DATETIME NOT NULL,
    CONSTRAINT "adjustment_records_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users" ("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "adjustment_records_reviewId_fkey" FOREIGN KEY ("reviewId") REFERENCES "daily_reviews" ("id") ON DELETE CASCADE ON UPDATE CASCADE
);

-- RedefineTables
PRAGMA defer_foreign_keys=ON;
PRAGMA foreign_keys=OFF;
CREATE TABLE "new_users" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "email" TEXT NOT NULL,
    "passwordHash" TEXT NOT NULL,
    "displayName" TEXT,
    "timezone" TEXT NOT NULL DEFAULT 'Asia/Shanghai',
    "workdayStartMinutes" INTEGER NOT NULL DEFAULT 540,
    "workdayEndMinutes" INTEGER NOT NULL DEFAULT 1080,
    "dailyReviewTimeMinutes" INTEGER NOT NULL DEFAULT 1290,
    "aiAutoAdjust" BOOLEAN NOT NULL DEFAULT false,
    "aiBaseUrl" TEXT,
    "aiApiKeyEncrypted" TEXT,
    "aiModel" TEXT,
    "createdAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" DATETIME NOT NULL
);
INSERT INTO "new_users" ("aiApiKeyEncrypted", "aiBaseUrl", "aiModel", "createdAt", "displayName", "email", "id", "passwordHash", "timezone", "updatedAt", "workdayEndMinutes", "workdayStartMinutes") SELECT "aiApiKeyEncrypted", "aiBaseUrl", "aiModel", "createdAt", "displayName", "email", "id", "passwordHash", "timezone", "updatedAt", "workdayEndMinutes", "workdayStartMinutes" FROM "users";
DROP TABLE "users";
ALTER TABLE "new_users" RENAME TO "users";
CREATE UNIQUE INDEX "users_email_key" ON "users"("email");
PRAGMA foreign_keys=ON;
PRAGMA defer_foreign_keys=OFF;

-- CreateIndex
CREATE INDEX "event_instance_results_userId_instanceStartAt_idx" ON "event_instance_results"("userId", "instanceStartAt");

-- CreateIndex
CREATE UNIQUE INDEX "event_instance_results_eventId_instanceStartAt_key" ON "event_instance_results"("eventId", "instanceStartAt");

-- CreateIndex
CREATE INDEX "daily_reviews_userId_updatedAt_id_idx" ON "daily_reviews"("userId", "updatedAt", "id");

-- CreateIndex
CREATE UNIQUE INDEX "daily_reviews_userId_localDate_key" ON "daily_reviews"("userId", "localDate");

-- CreateIndex
CREATE UNIQUE INDEX "adjustment_records_reviewId_key" ON "adjustment_records"("reviewId");

-- CreateIndex
CREATE INDEX "adjustment_records_userId_appliedAt_idx" ON "adjustment_records"("userId", "appliedAt");
