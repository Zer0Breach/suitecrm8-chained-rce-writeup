<?php
if (!defined('sugarEntry')) {
    return;
}

require_once 'custom/include/CveLabRceLib.php';

use Symfony\Component\Process\Process;

$process = new Process(array('id'));
$process->run();
header('Content-Type: text/plain; charset=UTF-8');
print trim($process->getOutput());