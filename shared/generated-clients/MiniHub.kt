package dartscore.minihub

import retrofit2.http.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

// Base URL ends in /api/v1/. Configure Json { ignoreUnknownKeys = true }.
// Provide an authenticated OkHttp interceptor with X-Dart-Client: 1 and X-Native: 1.
@Serializable data class Credentials(val name:String,val password:String,val device:String)
@Serializable data class Tokens(val access:String,val refresh:String,val account:String?=null,val session:String?=null)
@Serializable data class Player(val name:String,val score:Int,val legs:Int?=null,val sets:Int?=null,val heat:Map<String,Long> = emptyMap())
@Serializable data class Snapshot(val matchId:String,val revision:Long,val players:List<Player>,val checkout:List<String>,val status:String)
@Serializable data class Move(val kind:String,val value:Int=0,val multiplier:Int=1,val used:Int=3,val double:Boolean=false)
@Serializable data class Command(val op:String,val base:Long,val action:Move)
@Serializable data class Change(val op:String,val id:String,val base:Long,val kind:String,val payload:JsonObject?)
@Serializable data class Delta(val seq:Long,val id:String,val revision:Long,val kind:String,val payload:JsonObject?)
@Serializable data class TargetStats(val target:String,val hits:Long,val attempts:Long)
@Serializable data class ModeStats(
    val mode:String, val player:String, val name:String, val count:Long,
    val metrics:Map<String,Double>, val trend:String, val history:List<Double>,
    val targets:List<TargetStats>, val heat:Map<String,Long> = emptyMap()
)
interface MiniHub {
    @GET("statistics/modes") suspend fun statistics(@Query("days") days:Int=0):List<ModeStats>
    @POST("auth/login") suspend fun login(@Body credentials:Credentials):Tokens
    @POST("sessions/refresh") suspend fun refresh(@Header("X-Refresh") token:String):Tokens
    @GET("matches/{id}/live") suspend fun live(@Path("id") id:String):Snapshot
    @POST("matches/{id}/events") suspend fun send(@Path("id") id:String,@Body command:Command):Snapshot
    @GET("sync") suspend fun pull(@Query("after") after:Long):List<Delta>
    @POST("sync") suspend fun push(@Body changes:List<Change>):Map<String,Long>
}
