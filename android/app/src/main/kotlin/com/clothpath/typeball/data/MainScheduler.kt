package com.clothpath.typeball.data

import android.os.Handler
import android.os.Looper
import com.clothpath.typeball.core.CandidateItem
import com.clothpath.typeball.core.Cancellable
import com.clothpath.typeball.core.Scheduler
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** One per process: its single worker is the only thread that touches the CandidateEngine. */
object MainScheduler : Scheduler {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { Thread(it, "Candidates") }

    override fun now() = System.nanoTime() / 1e9

    override fun schedule(delay: Double, action: () -> Unit): Cancellable {
        val task = Runnable(action)
        main.postDelayed(task, (delay * 1000).toLong())
        return Cancellable { main.removeCallbacks(task) }
    }

    override fun background(work: () -> List<CandidateItem>, done: (List<CandidateItem>) -> Unit): Cancellable {
        val cancelled = AtomicBoolean()
        worker.execute {
            if (cancelled.get()) return@execute
            val result = work()
            main.post { if (!cancelled.get()) done(result) }
        }
        return Cancellable { cancelled.set(true) }
    }
}
