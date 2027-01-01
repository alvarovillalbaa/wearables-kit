package dev.watchagents.wear

data class Run(val id: String, val title: String, val summary: String?, val status: String, val provider: String, val displayName: String, val hitlId: String?, val hitlLabel: String?, val followUpStatus: String?)
data class DailyCount(val day: String, val count: Int)
