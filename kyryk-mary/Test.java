package com.kyrykmry.learn;
import java.util.*;
public class Test {
 public static void main(String[] args) {
  for(String zone:new String[]{"Europe/Moscow","America/New_York","Asia/Tokyo"}){
   Calendar c=Calendar.getInstance(TimeZone.getTimeZone(zone));
   c.set(2026,11,14,19,59,59);
   assert !Streak.schedule(c,"2026-12-13").night;
   c.set(2026,11,14,20,0,0);
   assert Streak.schedule(c,"2026-12-13").night;
   assert !Streak.schedule(c,"2026-12-14").night;
   assert !Streak.schedule(c,"").night;
   assert !Streak.schedule(c,"2026-12-12").night;
   Calendar next=(Calendar)c.clone();
   next.setTimeInMillis(Streak.schedule(c,"2026-12-13").next);
   assert next.get(Calendar.HOUR_OF_DAY)==0 && next.get(Calendar.DAY_OF_MONTH)==15;
   next.setTimeInMillis(Streak.schedule(c,"2026-12-14").next);
   assert next.get(Calendar.HOUR_OF_DAY)==20 && next.get(Calendar.DAY_OF_MONTH)==15;
   System.out.println(zone+" OK");
  }
 }
}
